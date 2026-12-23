"""Synthesizes the bomb blasts from nothing (PO 2026-12-23): python -I tools/audio/explosions.py [out_dir]

Each blast is layered: a crack, a kick, a roar made of noise bands whose highs die first (as in air),
and a low "-ng" that rings on after the bang (the end of a spoken "boom"/"hong"). No early echoes and
little at 200-600 Hz, which sound like a box. No recording is used, so the sounds are the project's
own. Same seeds, same files.
"""
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
PEAK = 10 ** (-1.5 / 20.0)
# Centre of each noise band (Hz): level, and how long it takes to die (s).
ROAR = {
    45: (0.75, 0.50), 70: (1.00, 0.46), 105: (1.00, 0.40), 160: (0.75, 0.32), 250: (0.36, 0.24),
    400: (0.26, 0.19), 640: (0.42, 0.18), 1000: (0.55, 0.16), 1700: (0.65, 0.15), 2900: (0.62, 0.12),
    5000: (0.50, 0.095), 8500: (0.32, 0.07),
}
# Overtones of the ring: level and decay (s). The upper ones carry it on small speakers.
# Kept weak and wandering (WANDER): steady strong overtones at 100-200 Hz sound like a speaker box.
RING = ((1.00, 0.52), (0.50, 0.40), (0.18, 0.28), (0.06, 0.20))
WANDER = 0.045
# Depth (dB), centre (Hz) and width (octaves) of the dip that takes the box out of the whole sound.
DIP = (-6.0, 230.0, 0.75)
# The PO picked one sound (2026-12-23, the 4th here) with a shorter ring; the others are small variations
# of it. From RING_HOLD on, the tail is let go with a time constant of LET_GO, and the file ends at SECONDS.
RING_HOLD = 0.35
LET_GO = 0.16
LOW_LENGTH = 0.6
SECONDS = 1.1
MADE_SECONDS = 2.2  # Synthesized longer than kept: the picked sound's noise depends on this length.
# name: (seed, ring pitch (Hz), length of the roar and ring, brightness, ring level: PO 2026-12-23, fainter)
BLASTS = {
    "explosion_1": (11, 53.0, 1.25, 0.90, 0.75),
    "explosion_2": (23, 49.0, 1.30, 0.80, 0.78),
    "explosion_3": (37, 55.0, 1.20, 0.95, 0.75),
    "explosion_4": (53, 51.0, 1.30, 0.85, 0.78),
}


def band(rng, size, centre, octaves=0.42):
    """Noise around `centre` Hz at RMS 1."""
    spectrum = np.fft.rfft(rng.standard_normal(size))
    hertz = np.maximum(np.fft.rfftfreq(size, 1.0 / RATE), 1.0)
    out = np.fft.irfft(spectrum * np.exp(-0.5 * (np.log2(hertz / centre) / octaves) ** 2), size)
    return out / np.sqrt(np.mean(out ** 2))


def dip(signal):
    depth, centre, octaves = DIP
    spectrum = np.fft.rfft(signal, signal.size * 2)
    away = np.log2(np.maximum(np.fft.rfftfreq(signal.size * 2, 1.0 / RATE), 1.0) / centre) / octaves
    return np.fft.irfft(spectrum * 10.0 ** (depth * np.exp(-0.5 * away ** 2) / 20.0))[:signal.size]


def blast(seed, ring_pitch, length, bright, ring_level):
    rng = np.random.default_rng(seed)
    size = int(MADE_SECONDS * RATE)
    t = np.arange(size) / RATE

    roar = np.zeros(size)
    for centre, (gain, decay) in ROAR.items():
        if centre > 600:
            gain *= bright
        # The low bands hum on like the ring does, so they are let go sooner too.
        decay *= LOW_LENGTH if centre < 200 else 1.0
        rise = 0.0015 + 0.35 / centre  # low bands cannot start at once
        fade = 0.8 * np.exp(-t / (decay * length * 0.55)) + 0.2 * np.exp(-t / (decay * length * 1.5))
        roar += gain * band(rng, size, centre) * (1.0 - np.exp(-t / rise)) * fade

    # The "-ng": drops onto its pitch and hums there, wandering a little so it is no plain tone.
    drift = 1.0 + WANDER * band(rng, size, 7.0)
    pitch = ring_pitch * (1.0 + 0.9 * np.exp(-t / 0.045)) * drift
    phase = 2.0 * np.pi * np.cumsum(pitch) / RATE
    ring = np.zeros(size)
    for i, (gain, decay) in enumerate(RING):
        ring += gain * np.sin(phase * (i + 1) + rng.uniform(0.0, 0.6)) * np.exp(-t / (decay * length))
    ring *= 1.0 - np.exp(-t / 0.012)

    kick = np.sin(2.0 * np.pi * np.cumsum(48.0 + 130.0 * np.exp(-t / 0.022)) / RATE) * np.exp(-t / 0.085)
    crack = bright * (band(rng, size, 2600.0, 0.9) * np.exp(-t / 0.007) + 0.4 * band(rng, size, 900.0, 0.7) * np.exp(-t / 0.018))

    bits = np.zeros(size)
    for at in rng.uniform(0.12, 0.75 * length, 18):
        start = int(at * RATE)
        span = min(int(rng.uniform(0.006, 0.02) * RATE), size - start)
        grain = band(rng, span, rng.uniform(900.0, 3000.0), 0.6) * np.exp(-np.arange(span) / (span * 0.25))
        bits[start:start + span] += grain * rng.uniform(0.2, 1.0) * np.exp(-at / 0.3)

    # Drive the bass on its own: that gives it weight without the noise tearing.
    bass = np.tanh(0.8 * (0.75 * ring_level * ring + 1.1 * kick)) * 1.25
    mix = np.tanh(0.85 * (0.62 * roar + 1.05 * bass + 0.70 * crack + 0.05 * bits))
    mix = dip(mix)
    mix = (mix * np.exp(-np.maximum(t - RING_HOLD, 0.0) / LET_GO))[:int(SECONDS * RATE)]
    fade = int(0.2 * RATE)
    mix[-fade:] *= np.cos(np.linspace(0.0, np.pi / 2.0, fade)) ** 2
    return mix / np.abs(mix).max() * PEAK


def main():
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2] / "assets/audio/sfx"
    for name, numbers in BLASTS.items():
        samples = (blast(*numbers) * 32767.0).astype("<i2")
        with wave.open(str(folder / (name + ".wav")), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(samples.tobytes())
        print("%s %.2f s" % (name, samples.size / RATE))


if __name__ == "__main__":
    main()
