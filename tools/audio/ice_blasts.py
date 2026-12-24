"""Synthesizes the ice bomb's blasts from nothing (T-728): python -I tools/audio/ice_blasts.py [out_dir]

Unlike the fiery bombs there is hardly any bass boom: a hard crack, a short thump, cold air rushing
out and falling in pitch, ice crackling as everything freezes over, and glassy splinters that ring and
scatter. No recording is used, so the sounds are the project's own. Same seeds, same files.
"""
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
PEAK = 10 ** (-1.5 / 20.0)
SECONDS = 1.25
# name: (seed, pitch of the glass, how many splinters)
BLASTS = {
    "ice_explosion_1": (7, 1.00, 70),
    "ice_explosion_2": (19, 0.90, 78),
    "ice_explosion_3": (41, 1.12, 64),
}
# Overtones of a struck piece of ice or glass: not whole multiples, the upper ones die sooner.
PARTIALS = ((1.0, 1.0, 1.0), (2.32, 0.55, 0.6), (4.25, 0.28, 0.35))


def band(rng, size, centre, octaves):
    """Noise around `centre` Hz at RMS 1."""
    spectrum = np.fft.rfft(rng.standard_normal(size))
    hertz = np.maximum(np.fft.rfftfreq(size, 1.0 / RATE), 1.0)
    out = np.fft.irfft(spectrum * np.exp(-0.5 * (np.log2(hertz / centre) / octaves) ** 2), size)
    return out / np.sqrt(np.mean(out ** 2))


def splinter(rng, pitch, ring):
    t = np.arange(int(min(ring * 6.0, 0.9) * RATE)) / RATE
    out = np.zeros(t.size)
    for ratio, gain, decay in PARTIALS:
        hertz = pitch * ratio * rng.uniform(0.985, 1.015)
        if hertz < 15000.0:
            out += gain * np.sin(2.0 * np.pi * hertz * t + rng.uniform(0.0, 6.28)) * np.exp(-t / (ring * decay))
    return out * (1.0 - np.exp(-t / 0.0004))


def add(mix, piece, start):
    end = min(start + piece.size, mix.size)
    if start < end:
        mix[start:end] += piece[:end - start]


def blast(seed, glass, count):
    rng = np.random.default_rng(seed)
    size = int(SECONDS * RATE)
    t = np.arange(size) / RATE

    crack = 1.0 * band(rng, size, 3200.0, 0.9) * np.exp(-t / 0.010) + 0.5 * band(rng, size, 1100.0, 0.7) * np.exp(-t / 0.030)
    # A second, smaller crack right after: ice splitting rather than a bang.
    late = np.maximum(t - 0.045, 0.0)
    crack += 0.55 * band(rng, size, 4300.0, 0.7) * np.exp(-late / 0.012) * (t >= 0.045)
    thump = np.sin(2.0 * np.pi * np.cumsum(72.0 + 150.0 * np.exp(-t / 0.018)) / RATE) * np.exp(-t / 0.10)

    # Cold air: noise bands that hand over from high to low.
    air = np.zeros(size)
    for centre, at, wide in ((6500.0, 0.03, 0.09), (4200.0, 0.10, 0.13), (2600.0, 0.19, 0.18), (1600.0, 0.30, 0.22)):
        air += band(rng, size, centre, 0.5) * np.exp(-0.5 * ((t - at) / wide) ** 2) * np.exp(-t / 0.42)
    air *= 1.0 - np.exp(-t / 0.006)

    # Freezing over: a dense run of tiny snaps that thins out.
    crackle = np.zeros(size)
    for at in rng.exponential(0.17, 190):
        span = int(rng.uniform(0.0015, 0.006) * RATE)
        snap = band(rng, max(span, 64), rng.uniform(2500.0, 8000.0), 0.5)
        snap *= np.exp(-np.arange(snap.size) / (snap.size * 0.22))
        add(crackle, snap * rng.uniform(0.15, 1.0) * np.exp(-at / 0.45), int((0.03 + at) * RATE))

    # Splinters: a burst of clinks, later ones quieter, higher and more scattered.
    clinks = np.zeros(size)
    for at in np.sort(rng.exponential(0.16, count)):
        pitch = glass * rng.uniform(1700.0, 5200.0) * (1.0 + 0.5 * min(at, 0.6))
        add(clinks, splinter(rng, pitch, rng.uniform(0.018, 0.085)) * rng.uniform(0.2, 1.0) * np.exp(-at / 0.32), int((0.02 + at) * RATE))

    # A faint chime that hangs in the cold air.
    chime = np.zeros(size)
    for ratio in (1.0, 1.49, 2.13):
        add(chime, splinter(rng, 2100.0 * glass * ratio, 0.20) / ratio, int(0.05 * RATE))

    mix = 0.42 * crack + 0.85 * thump + 0.26 * air + 0.30 * crackle + 0.20 * clinks + 0.10 * chime
    mix = np.tanh(1.15 * mix)
    fade = int(0.25 * RATE)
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
