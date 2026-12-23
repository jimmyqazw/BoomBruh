"""Punch sounds in the manner of the original's, layered from CC0 recordings (see assets/audio/sfx/CREDITS.md).

python -I tools/audio/punches.py <folder with <freesound id>.f32, mono 44.1 kHz> <output folder>

The shapes below are rounded measurements (loudness over time, balance of octave bands); no original audio is used.
"""
import sys
import wave

import numpy as np

RATE = 44100
BANDS = (20, 60, 120, 250, 500, 1000, 2000, 4000, 9000)
# Away from the original where the PO asked for it (dB per band, 2026-12-23). "Muffled": less sub bass, more
# knock between 250 Hz and 2 kHz. "Like firecrackers when there are many": no crack on top, a rounded
# front, short tails, and three takes of every strength.
KNOCK = (-5, 1, 4, 6, 6, 4, -3, -6)
KNOCK_STRONG = (-9, 0, 5, 9, 10, 9, 0, -5)
FRONT_SECONDS = .006
HISS_FROM = 2000   # bands from here up have no needles and are gone sooner, so no fizz is left behind
HISS_FALL = 90.0   # dB per second
TAKES = ((1., 0), (.90, 1), (1.11, 2))  # speed, how far the layers' gains are turned round
# Where the hit lands in each recording, in seconds.
HIT = {'118513': .05, '244513': .02, '111739': .035, '399183': .105, '114683': .195, '344669': .13}

# name: seconds, loudness (rms of the loudest 50 ms), layers (recording, speed, gain),
#       level [(time, dB)], balance {time: dB per band}
PUNCHES = {
    'weak': (.40, .20, (('344669', 1., 1.), ('244513', .8, .8), ('118513', 1.2, .8), ('114683', .8, .5)),
               ((0, -20), (.012, -11), (.05, -14), (.10, -16), (.15, -25), (.20, -35), (.30, -55), (.40, -80)),
               {.0: (-6, -7, -5, -13, -15, -15, -16, -26), .06: (-11, -4, -14, -17, -20, -11, -12, -30),
                .17: (-18, -18, -18, -22, -19, -6, -5, -32)}),
    'normal': (.31, .18, (('244513', 1., 1.), ('111739', 1.1, .8), ('399183', 1., .7), ('344669', 1.1, .5)),
                 ((0, -17), (.01, -15), (.11, -15), (.14, -20), (.18, -24), (.23, -33), (.28, -44), (.31, -70)),
                 {.0: (-30, -20, -2, -8, -11, -10, -13, -30), .06: (-24, -3, -11, -18, -18, -10, -5, -25),
                  .17: (-21, -19, -18, -21, -19, -5, -2, -28)}),
    'strong': (.55, .44, (('111739', .9, 1.), ('118513', .8, 1.), ('399183', .9, .8), ('344669', .9, .4)),
                 ((0, -8), (.03, -4), (.10, -3), (.18, -7), (.22, -17), (.30, -26), (.40, -38), (.55, -70)),
                 {.0: (-7, -8, -5, -9, -16, -14, -14, -16), .06: (-2, -9, -14, -21, -21, -17, -10, -16),
                  .17: (-1, -12, -23, -26, -23, -20, -13, -24), .42: (-3, -6, -17, -20, -18, -16, -13, -19)}),
}


def band(x: np.ndarray, low: float, high: float) -> np.ndarray:
    """One octave band; steep enough that neighbours stay apart, zero phase so the hit stays sharp."""
    size = x.size * 2
    hz = np.maximum(np.fft.rfftfreq(size, 1 / RATE), 1)
    gain = 1 / np.sqrt(1 + (low / hz) ** 10) / np.sqrt(1 + (hz / high) ** 10)
    return np.fft.irfft(np.fft.rfft(x, size) * gain, size)[:x.size]


def smooth(power: np.ndarray, seconds: float) -> np.ndarray:
    width = int(seconds * RATE) | 1
    return np.convolve(np.pad(power, width // 2, mode='edge'), np.ones(width) / width, 'valid')


def loudest(x: np.ndarray) -> float:
    return float(np.sqrt(np.convolve(x ** 2, np.ones(2205) / 2205, 'valid').max()))


def hold_down(x: np.ndarray, top: float) -> np.ndarray:
    """Keeps peaks under `top` by turning the level down smoothly: flattening the wave itself is heard as a pop."""
    reach = int(.004 * RATE)
    padded = np.pad(np.abs(x), reach)
    peak = np.lib.stride_tricks.sliding_window_view(padded, 2 * reach + 1).max(1)
    gain = np.minimum(1, top / np.maximum(peak, 1e-9))
    shape = np.hanning(2 * reach + 1)
    return x * np.convolve(np.pad(gain, reach, mode='edge'), shape / shape.sum(), 'valid')


def layers(folder: str, parts: tuple, count: int) -> np.ndarray:
    """The recordings with their hits lined up, plus a diffuse tail made from the same mix."""
    mix = np.zeros(count)
    for name, speed, gain in parts:
        x = np.fromfile('%s/%s.f32' % (folder, name), '<f4').astype(float)[int(HIT[name] * RATE):]
        first = np.argmax(np.abs(x) > .35 * np.abs(x[:int(.06 * RATE)]).max())
        x = x[max(0, first - 40):]
        x = np.interp(np.arange(0, x.size - 1, speed), np.arange(x.size), x)[:count]
        mix[:x.size] += gain * x / loudest(x)
    time = np.arange(count) / RATE
    room = np.random.default_rng(7).standard_normal(count) * np.exp(-time / .35) * np.minimum(1, time / .04)
    tail = np.fft.irfft(np.fft.rfft(mix, count * 2) * np.fft.rfft(room, count * 2), count * 2)[:count]
    return mix + .06 * tail * loudest(mix) / loudest(tail)


def punch(folder: str, name: str, speed: float, turn: int) -> np.ndarray:
    seconds, loudness, parts, level, balance = PUNCHES[name]
    gains = [part[2] for part in parts]
    parts = tuple((part[0], part[1] * speed, gains[(i + turn) % len(gains)]) for i, part in enumerate(parts))
    count = int(seconds * RATE)
    time = np.arange(count) / RATE
    mix = layers(folder, parts, count)
    curve = np.interp(time, *zip(*level))
    knock = KNOCK_STRONG if name == 'strong' else KNOCK
    out = np.zeros(count)
    for i, (low, high) in enumerate(zip(BANDS, BANDS[1:])):
        x = band(mix, low, high)
        # Low bands need a longer window than one of their own cycles.
        heard = np.sqrt(smooth(x ** 2, max(.02, 1.5 / low))) + 1e-7
        share = np.interp(time, list(balance), [row[i] for row in balance.values()])
        x = x / heard
        if low >= HISS_FROM:
            x = hold_down(x, 1.8) * 10 ** (-HISS_FALL * time / 20)
        out += x * 10 ** ((curve + share + knock[i]) / 20)
    out = band(out, 5, 6000)
    out *= .5 - .5 * np.cos(np.pi * np.minimum(1, time / FRONT_SECONDS))
    # The heavy ones are pressed harder, so they are as loud as they can be.
    crest = 1.75 if name == 'strong' else 2.4
    for _again in range(3):
        out = hold_down(out, crest * loudest(out))
    out *= loudness / loudest(out)
    fade = int(.02 * RATE)
    out[-fade:] *= np.linspace(1, 0, fade)
    return out


if __name__ == '__main__':
    for key in PUNCHES:
        for take, (faster, turned) in enumerate(TAKES):
            with wave.open('%s/punch_%s_%d.wav' % (sys.argv[2], key, take + 1), 'wb') as out_file:
                out_file.setnchannels(1)
                out_file.setsampwidth(2)
                out_file.setframerate(RATE)
                out_file.writeframes((punch(sys.argv[1], key, faster, turned) * 32767).astype('<i2').tobytes())
