#!/usr/bin/env python3
"""Procedural audio for the project (T-604 SFX, T-605 music and announcer).

Everything is synthesized here from oscillators and seeded noise, so the output is the
project's own work: no samples, no third-party or BombSquad audio. Runs on the Python
standard library only and always writes the same bytes.

    python3 tools/audio/synth.py sfx      # assets/audio/sfx/*.wav
    python3 tools/audio/synth.py all      # every group this script knows
"""
from __future__ import annotations

import math
import os
import random
import struct
import sys
import wave

SR = 22050
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
TAU = math.tau


# ---------------------------------------------------------------- primitives

def silence(seconds: float) -> list[float]:
    return [0.0] * max(0, int(seconds * SR))


def mix(dest: list[float], src: list[float], at: float = 0.0, gain: float = 1.0) -> list[float]:
    start = int(at * SR)
    need = start + len(src)
    if need > len(dest):
        dest.extend([0.0] * (need - len(dest)))
    for i, v in enumerate(src):
        dest[start + i] += v * gain
    return dest


def env(n: int, attack: float, decay: float, sustain: float = 0.0, release: float = 0.0) -> list[float]:
    """Attack/decay to sustain, release over the last `release` seconds (all in seconds)."""
    a = max(1, int(attack * SR))
    d = max(1, int(decay * SR))
    r = int(release * SR)
    out = []
    for i in range(n):
        if i < a:
            v = i / a
        elif i < a + d:
            v = 1.0 - (1.0 - sustain) * (i - a) / d
        else:
            v = sustain
        if r and i >= n - r:
            v *= max(0.0, (n - i) / r)
        out.append(v)
    return out


def exp_env(n: int, tau: float, attack: float = 0.002) -> list[float]:
    a = max(1, int(attack * SR))
    return [(i / a if i < a else 1.0) * math.exp(-(i / SR) / tau) for i in range(n)]


def tone(freq, seconds: float, kind: str = "sine", duty: float = 0.5, phase: float = 0.0) -> list[float]:
    """`freq` may be a number or a function of time t (seconds) for sweeps."""
    n = int(seconds * SR)
    out = []
    ph = phase
    f_of = freq if callable(freq) else (lambda _t, f=freq: f)
    for i in range(n):
        f = f_of(i / SR)
        ph = (ph + f / SR) % 1.0
        if kind == "sine":
            v = math.sin(TAU * ph)
        elif kind == "square":
            v = 1.0 if ph < duty else -1.0
        elif kind == "tri":
            v = 4.0 * abs(ph - 0.5) - 1.0
        elif kind == "saw":
            v = 2.0 * ph - 1.0
        else:
            raise ValueError(kind)
        out.append(v)
    return out


def noise(seconds: float, rng: random.Random) -> list[float]:
    return [rng.uniform(-1.0, 1.0) for _ in range(int(seconds * SR))]


def lowpass(x: list[float], cutoff) -> list[float]:
    """One-pole low-pass; `cutoff` in Hz, or a function of t."""
    out = []
    y = 0.0
    c_of = cutoff if callable(cutoff) else (lambda _t, c=cutoff: c)
    for i, v in enumerate(x):
        c = max(10.0, min(SR * 0.45, c_of(i / SR)))
        a = 1.0 - math.exp(-TAU * c / SR)
        y += a * (v - y)
        out.append(y)
    return out


def highpass(x: list[float], cutoff: float) -> list[float]:
    low = lowpass(x, cutoff)
    return [v - l for v, l in zip(x, low)]


def resonator(x: list[float], freq, bw: float) -> list[float]:
    """Two-pole band-pass (Klatt resonator); `freq` may be a function of the sample index."""
    out = []
    y1 = y2 = 0.0
    f_of = freq if callable(freq) else (lambda _i, f=freq: f)
    r = math.exp(-math.pi * bw / SR)
    for i, v in enumerate(x):
        f = f_of(i)
        c = -r * r
        b = 2.0 * r * math.cos(TAU * f / SR)
        a = 1.0 - b - c
        y = a * v + b * y1 + c * y2
        y2, y1 = y1, y
        out.append(y)
    return out


def mul(x: list[float], e: list[float]) -> list[float]:
    return [a * b for a, b in zip(x, e)]


def add(*parts: list[float]) -> list[float]:
    n = max(len(p) for p in parts)
    out = [0.0] * n
    for p in parts:
        for i, v in enumerate(p):
            out[i] += v
    return out


def fade_edges(x: list[float], seconds: float = 0.004) -> list[float]:
    n = min(len(x) // 2, int(seconds * SR))
    for i in range(n):
        g = i / max(1, n)
        x[i] *= g
        x[-1 - i] *= g
    return x


def write(path: str, x: list[float], peak_db: float = -1.0, loop: bool = False) -> None:
    peak = max((abs(v) for v in x), default=0.0)
    gain = (10 ** (peak_db / 20.0)) / peak if peak > 1e-9 else 0.0
    if not loop:
        fade_edges(x)
    frames = b"".join(struct.pack("<h", int(max(-1.0, min(1.0, v * gain)) * 32767)) for v in x)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(frames)


# ---------------------------------------------------------------- sound effects

def boom(rng: random.Random, length: float, body: float, crack: float) -> list[float]:
    n = noise(length, rng)
    rumble = lowpass(n, lambda t: 2400.0 * math.exp(-t / 0.12) + 140.0)
    rumble = mul(rumble, exp_env(len(rumble), length * 0.32, 0.001))
    thump = tone(lambda t: 38.0 + 90.0 * math.exp(-t / 0.05), length * 0.6)
    thump = mul(thump, exp_env(len(thump), body, 0.001))
    snap = mul(highpass(noise(0.08, rng), 1800.0), exp_env(int(0.08 * SR), 0.012, 0.0005))
    return add([v * 2.2 for v in rumble], [v * 0.9 for v in thump], [v * crack for v in snap])


def debris(rng: random.Random) -> list[float]:
    out = silence(1.1)
    for _ in range(26):
        at = rng.uniform(0.05, 0.95) ** 1.6
        click = mul(highpass(noise(0.03, rng), rng.uniform(900, 3000)), exp_env(int(0.03 * SR), 0.006, 0.0005))
        mix(out, click, at, rng.uniform(0.15, 0.6) * (1.1 - at))
    return out


def punch_hit(rng: random.Random, weight: float) -> list[float]:
    """weight 0 = weak, 1 = normal, 2 = strong."""
    length = 0.12 + 0.08 * weight
    knock = tone(lambda t: (70.0 + 40.0 * weight) + 220.0 * math.exp(-t / 0.018), length)
    knock = mul(knock, exp_env(len(knock), 0.04 + 0.03 * weight, 0.0008))
    slap = lowpass(noise(length, rng), 1400.0 + 900.0 * weight)
    slap = mul(slap, exp_env(len(slap), 0.018 + 0.01 * weight, 0.0005))
    return add([v * (0.7 + 0.25 * weight) for v in knock], [v * (1.2 + 0.4 * weight) for v in slap])


def swish(rng: random.Random, length: float = 0.16, low: float = 500.0, high: float = 3500.0) -> list[float]:
    n = noise(length, rng)
    swept = resonator(n, lambda i: low + (high - low) * math.sin(math.pi * i / max(1, len(n))), 900.0)
    return mul(swept, env(len(n), length * 0.45, length * 0.55))


def sweep(f0: float, f1: float, seconds: float, kind: str = "square", duty: float = 0.5, curve: float = 1.0) -> list[float]:
    return tone(lambda t: f0 + (f1 - f0) * (t / seconds) ** curve, seconds, kind, duty)


def blip(freq: float, seconds: float, kind: str = "square", duty: float = 0.5, tau: float = 0.06) -> list[float]:
    return mul(tone(freq, seconds, kind, duty), exp_env(int(seconds * SR), tau, 0.002))


def arpeggio(freqs: list[float], step: float, kind: str = "square", duty: float = 0.25, tail: float = 0.12) -> list[float]:
    out: list[float] = []
    for i, f in enumerate(freqs):
        mix(out, blip(f, step + tail, kind, duty, tau=step * 0.9 + 0.02), i * step, 0.6)
    return out


def crystal(rng: random.Random, count: int, length: float) -> list[float]:
    out = silence(length)
    for _ in range(count):
        at = rng.uniform(0.0, length * 0.55)
        f = rng.uniform(2200, 5200)
        ping = mul(tone(f, 0.25, "sine"), exp_env(int(0.25 * SR), rng.uniform(0.03, 0.09), 0.0005))
        mix(out, ping, at, rng.uniform(0.2, 0.5))
    return out


# Formant voice used for character grunts (T-604) and the announcer (T-605).
VOWELS = {
    "i": (270, 2290, 3010), "I": (390, 1990, 2550), "E": (530, 1840, 2480), "ae": (660, 1720, 2410),
    "A": (640, 1190, 2390), "a": (730, 1090, 2440), "O": (570, 840, 2410), "U": (440, 1020, 2240),
    "u": (300, 870, 2240), "R": (490, 1350, 1690), "o": (500, 900, 2400), "@": (500, 1500, 2500),
}
CONSONANTS = {
    "w": ("glide", (300, 610, 2200)), "j": ("glide", (280, 2250, 2900)), "r": ("glide", (310, 1060, 1380)),
    "l": ("glide", (360, 1300, 2900)), "n": ("nasal", (480, 1340, 2470)), "m": ("nasal", (480, 1270, 2130)),
    "T": ("fric", (6000, 0.25)), "s": ("fric", (6500, 0.7)), "f": ("fric", (5000, 0.25)),
    "h": ("fric", (1500, 0.35)), "z": ("vfric", (5500, 0.5)), "v": ("vfric", (4200, 0.3)),
    "t": ("stop", (4000, 0.9)), "d": ("vstop", (3000, 0.6)), "k": ("stop", (2500, 0.9)),
    "g": ("vstop", (2000, 0.6)), "p": ("stop", (1200, 0.8)), "b": ("vstop", (900, 0.6)),
}


def speak(phones: list[tuple[str, float]], rng: random.Random, pitch: tuple[float, float] = (130.0, 100.0),
          breath: float = 0.04) -> list[float]:
    """Very small Klatt-style synthesizer: a glottal pulse through three formant resonators,
    noise for fricatives and bursts. `phones` is [(symbol, seconds)]."""
    total = sum(d for _, d in phones)
    n = int(total * SR)
    # Per-sample targets.
    f_tracks = [[0.0] * n for _ in range(3)]
    voice_amp = [0.0] * n
    noise_amp = [0.0] * n
    noise_cut = [4000.0] * n
    cursor = 0
    last = VOWELS["@"]
    for sym, dur in phones:
        m = int(dur * SR)
        if sym in VOWELS:
            target, va, na, cut = VOWELS[sym], 1.0, 0.0, 4000.0
        elif sym in CONSONANTS:
            kind, data = CONSONANTS[sym]
            if kind in ("glide", "nasal"):
                target, va, na, cut = data, 0.55 if kind == "glide" else 0.35, 0.0, 4000.0
            elif kind == "fric":
                target, va, na, cut = last, 0.0, data[1], data[0]
            elif kind == "vfric":
                target, va, na, cut = last, 0.4, data[1], data[0]
            elif kind == "stop":
                target, va, na, cut = last, 0.0, data[1], data[0]
            else:
                target, va, na, cut = last, 0.25, data[1], data[0]
        else:  # pause
            target, va, na, cut = last, 0.0, 0.0, 4000.0
        for k in range(m):
            idx = cursor + k
            if idx >= n:
                break
            blend = min(1.0, k / max(1.0, 0.035 * SR))
            for f in range(3):
                f_tracks[f][idx] = last[f] + (target[f] - last[f]) * blend
            if sym in CONSONANTS and CONSONANTS[sym][0] in ("stop", "vstop"):
                burst = 1.0 if k < 0.025 * SR else 0.0
                voice_amp[idx] = va if k > 0.5 * m else 0.0
                noise_amp[idx] = na * burst
            else:
                voice_amp[idx] = va
                noise_amp[idx] = na
            noise_cut[idx] = cut
        if sym in VOWELS or (sym in CONSONANTS and CONSONANTS[sym][0] in ("glide", "nasal")):
            last = target
        cursor += m
    # Smooth amplitudes so segments do not click.
    voice_amp = lowpass(voice_amp, 40.0)
    noise_amp = lowpass(noise_amp, 120.0)
    # Glottal source with a falling pitch contour and a little jitter.
    src = []
    ph = 0.0
    for i in range(n):
        p = pitch[0] + (pitch[1] - pitch[0]) * i / max(1, n)
        ph = (ph + p * (1.0 + rng.uniform(-0.01, 0.01)) / SR) % 1.0
        src.append((1.0 - 2.0 * ph) * voice_amp[i] + rng.uniform(-1, 1) * breath * voice_amp[i])
    voiced = add(
        resonator(src, lambda i: f_tracks[0][i], 90.0),
        [v * 0.6 for v in resonator(src, lambda i: f_tracks[1][i], 110.0)],
        [v * 0.3 for v in resonator(src, lambda i: f_tracks[2][i], 160.0)],
    )
    hiss = [rng.uniform(-1, 1) * noise_amp[i] for i in range(n)]
    hiss = highpass(hiss, 1200.0)
    hiss = resonator(hiss, lambda i: noise_cut[i], 2500.0)
    return add(voiced, [v * 0.8 for v in hiss])


SFX_FILES: list[str] = []


def sfx(name: str, x: list[float], peak_db: float = -1.0) -> None:
    write(os.path.join(ROOT, "assets", "audio", "sfx", name + ".wav"), x, peak_db)
    SFX_FILES.append(name + ".wav")


def build_sfx() -> None:
    rng = random.Random(604)
    for i in range(3):
        sfx(f"explosion_{i + 1}", boom(rng, 1.3 + 0.15 * i, 0.16 + 0.03 * i, 0.6 + 0.2 * i))
    sfx("debris_1", debris(rng), -6.0)
    sfx("punch_weak_1", punch_hit(rng, 0.0), -4.0)
    for i in range(2):
        sfx(f"punch_{i + 1}", punch_hit(rng, 1.0))
    for i in range(2):
        sfx(f"punch_strong_{i + 1}", punch_hit(rng, 2.0))
    for i in range(2):
        sfx(f"swish_{i + 1}", swish(rng, 0.15 + 0.03 * i), -6.0)
    for i in range(2):
        sfx(f"impact_{i + 1}", lowpass(punch_hit(rng, 0.6), 900.0), -5.0)
    sfx("throw_1", swish(rng, 0.24, 300.0, 2200.0), -6.0)
    sfx("jump_1", mul(sweep(220, 520, 0.14, "square", 0.3, 0.7), exp_env(int(0.14 * SR), 0.08)), -10.0)
    sfx("land_1", mul(lowpass(noise(0.12, rng), 500.0), exp_env(int(0.12 * SR), 0.03, 0.0005)), -6.0)
    freeze = add(crystal(rng, 18, 0.7), [v * 0.5 for v in mul(highpass(noise(0.7, rng), 3000), exp_env(int(0.7 * SR), 0.2))])
    sfx("freeze_1", freeze, -3.0)
    shatter = add(crystal(rng, 40, 0.9), [v * 0.8 for v in mul(highpass(noise(0.5, rng), 2000), exp_env(int(0.5 * SR), 0.08, 0.001))])
    sfx("shatter_1", shatter)
    sfx("hiss_1", mul(highpass(noise(0.8, rng), 4000.0), env(int(0.8 * SR), 0.05, 0.75)), -8.0)
    sfx("pickup_1", arpeggio([523.25, 659.25, 783.99, 1046.5], 0.055), -4.0)
    sfx("heal_1", arpeggio([392.0, 523.25, 659.25, 783.99, 1046.5, 1318.5], 0.05, "tri", 0.5, 0.25), -4.0)
    sfx("powerdown_1", arpeggio([783.99, 659.25, 523.25, 392.0], 0.07, "square", 0.25), -8.0)
    sfx("tick_1", blip(880.0, 0.12, "square", 0.5, 0.04), -8.0)
    sfx("tick_final_1", blip(1320.0, 0.18, "square", 0.5, 0.06), -6.0)
    sfx("round_start_1", add(blip(523.25, 0.2, "square", 0.25, 0.1), [0.0] * int(0.0)), -6.0)
    whistle = mul(tone(lambda t: 2100.0 + 90.0 * math.sin(TAU * 28.0 * t), 0.55, "sine"), env(int(0.55 * SR), 0.02, 0.4, 0.8, 0.12))
    sfx("whistle_1", whistle, -4.0)
    horn = add(*(mul(tone(f, 1.1, "saw"), env(int(1.1 * SR), 0.03, 0.2, 0.8, 0.25)) for f in (233.08, 293.66, 349.23)))
    sfx("horn_1", lowpass(horn, 1800.0), -3.0)
    sfx("score_1", arpeggio([659.25, 987.77], 0.09, "square", 0.5, 0.3), -5.0)
    sfx("spawn_1", add(arpeggio([1046.5, 1567.98, 2093.0], 0.04, "tri", 0.5, 0.2), crystal(rng, 6, 0.35)), -8.0)
    sfx("warn_1", add(blip(1760.0, 0.09, "square", 0.5, 0.03), [0.0]), -8.0)
    sfx("activate_1", add(blip(660.0, 0.08, "square", 0.25, 0.03), mix(silence(0.0), blip(990.0, 0.1, "square", 0.25, 0.04), 0.09)), -8.0)
    sticky = mul(lowpass(noise(0.18, rng), lambda t: 1800.0 - 6000.0 * t), exp_env(int(0.18 * SR), 0.05))
    sfx("sticky_1", sticky, -6.0)
    sfx("shield_up_1", mul(sweep(300, 1200, 0.35, "tri"), env(int(0.35 * SR), 0.02, 0.33)), -6.0)
    sfx("shield_hit_1", mul(add(tone(1400.0, 0.2, "tri"), tone(2100.0, 0.2, "sine")), exp_env(int(0.2 * SR), 0.05)), -6.0)
    sfx("shield_down_1", mul(sweep(1200, 200, 0.4, "tri"), env(int(0.4 * SR), 0.01, 0.39)), -6.0)
    sfx("curse_1", mul(add(sweep(300, 150, 0.6, "square", 0.5), sweep(317, 158, 0.6, "square", 0.5)), env(int(0.6 * SR), 0.02, 0.58)), -9.0)
    sfx("block_1", mul(tone(1800.0, 0.1, "square", 0.5), exp_env(int(0.1 * SR), 0.02)), -8.0)
    for i in range(3):
        grunt = speak([("h", 0.03), ("A", 0.09 + 0.01 * i), ("p", 0.04)], rng, (170.0 + 15 * i, 140.0))
        sfx(f"voice_grunt_{i + 1}", grunt, -6.0)
    for i in range(3):
        hurt = speak([("U", 0.05), ("o", 0.1), ("f", 0.06)], rng, (200.0 + 20 * i, 120.0))
        sfx(f"voice_hurt_{i + 1}", hurt, -5.0)
    sfx("voice_death_1", speak([("a", 0.12), ("R", 0.18), ("@", 0.22)], rng, (210.0, 80.0)), -4.0)
    sfx("voice_fall_1", speak([("a", 0.25), ("a", 0.5), ("A", 0.35)], rng, (320.0, 160.0)), -5.0)
    shot = random.Random(523)                           # own seed, so the sounds above stay the same
    crack = mul(highpass(noise(0.6, shot), 700.0), exp_env(int(0.6 * SR), 0.014, 0.0004))
    thump = mul(lowpass(noise(0.9, shot), lambda t: 1500.0 - 1400.0 * min(t, 1.0)), exp_env(int(0.9 * SR), 0.10, 0.001))
    body = mul(tone(lambda t: 44.0 + 95.0 * math.exp(-t * 16.0), 0.9), exp_env(int(0.9 * SR), 0.20, 0.002))
    sfx("cannon_1", mix(add([v * 0.4 for v in crack], thump, body), mul(lowpass(noise(0.6, shot), 600.0), exp_env(int(0.6 * SR), 0.18, 0.01)), 0.16, 0.25))
    rail = random.Random(527)                           # T-527 railway: crossing bell (two strikes, loops), horn, passing train
    def strike(f: float) -> list[float]:
        n = int(0.5 * SR)
        return add(*[mul(tone(f * k, 0.5), exp_env(n, t, 0.001)) for k, t in ((1.0, 0.22), (2.76, 0.08), (5.4, 0.03))])
    sfx("rail_bell_1", fade_edges(mix(mix(silence(0.84), strike(1320.0), 0.0, 0.8), strike(1320.0), 0.42, 0.8), 0.002), -7.0)
    blow = env(int(1.1 * SR), 0.05, 0.12, 1.0, 0.25)
    horn = add(*[lowpass(tone(f, 1.1, "saw"), 1400.0) for f in (277.0, 349.0, 415.0)])
    sfx("rail_horn_1", mul(horn, blow), -3.0)
    n = int(2.6 * SR); swell = [math.sin(math.pi * i / n) ** 1.5 for i in range(n)]
    rumble = mul(lowpass(noise(2.6, rail), 180.0), swell)
    for k in range(10):                                 # wheels on the rail joints, pairs a car length apart
        at = 0.25 + 0.21 * k + (0.06 if k % 2 else 0.0)
        mix(rumble, mul(lowpass(noise(0.05, rail), 900.0), exp_env(int(0.05 * SR), 0.012)), at, 0.5 * math.sin(math.pi * at / 2.6))
    sfx("rail_pass_1", rumble, -3.0)
    write_credits("sfx", SFX_FILES, "音效（T-604）")


def write_credits(folder: str, files: list[str], what: str) -> None:
    lines = [
        f"# CREDITS — {what}",
        "",
        "每個檔案都由本專案的 `tools/audio/synth.py` 以振盪器與固定種子的雜訊程式合成，",
        "沒有使用任何下載素材、第三方取樣或 BombSquad 原版音檔。著作權屬本專案，無須署名。",
        "",
        "| 檔名 | 來源 | 授權 |",
        "| :--- | :--- | :--- |",
    ]
    for name in sorted(files):
        lines.append(f"| `{name}` | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |")
    with open(os.path.join(ROOT, "assets", "audio", folder, "CREDITS.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------- music (T-605)

def midi(n: float) -> float:
    return 440.0 * 2 ** ((n - 69) / 12.0)


def kick() -> list[float]:
    x = tone(lambda t: 48.0 + 110.0 * math.exp(-t / 0.03), 0.22)
    return mul(x, exp_env(len(x), 0.09, 0.001))


def snare(rng: random.Random) -> list[float]:
    body = mul(tone(190.0, 0.16, "tri"), exp_env(int(0.16 * SR), 0.05))
    hiss = mul(highpass(noise(0.18, rng), 1500.0), exp_env(int(0.18 * SR), 0.06, 0.001))
    return add([v * 0.6 for v in body], [v * 0.9 for v in hiss])


def hat(rng: random.Random, open_: bool = False) -> list[float]:
    length = 0.18 if open_ else 0.05
    return mul(highpass(noise(length, rng), 6000.0), exp_env(int(length * SR), 0.06 if open_ else 0.015, 0.0005))


def note(freq: float, seconds: float, kind: str, duty: float = 0.5, decay: float = 0.25, sustain: float = 0.4) -> list[float]:
    n = int(seconds * SR)
    return mul(tone(freq, seconds, kind, duty), env(n, 0.004, decay, sustain, min(0.03, seconds * 0.3)))


SCALES = {"major": [0, 2, 4, 5, 7, 9, 11], "minor": [0, 2, 3, 5, 7, 8, 10], "mixo": [0, 2, 4, 5, 7, 9, 10]}
LEAD_RHYTHMS = [
    [0, 2, 4, 6, 8, 10, 12, 14], [0, 3, 6, 8, 10, 12], [0, 2, 3, 6, 8, 11, 12, 14],
    [0, 4, 6, 8, 12], [0, 2, 4, 7, 8, 10, 12, 15], [0, 6, 8, 10, 14],
]


def render_track(spec: dict, rng: random.Random) -> list[float]:
    bpm = spec["bpm"]
    bars = spec["bars"]
    step = 60.0 / bpm / 4.0  # sixteenth
    total = bars * 16 * step
    n = int(round(total * SR))
    out = [0.0] * n
    root = spec["root"]
    scale = SCALES[spec["scale"]]
    prog = spec["chords"]  # scale degrees (0-based) per bar, cycled
    drums = spec["drums"]  # {"k": "x...", "s": ..., "h": ...} 16 chars
    gains = spec.get("gains", {})

    def degree_to_midi(deg: int, octave: int) -> int:
        return root + 12 * octave + scale[deg % 7] + 12 * (deg // 7)

    def put(x: list[float], at: float, gain: float) -> None:
        start = int(round(at * SR))
        for i, v in enumerate(x):
            out[(start + i) % n] += v * gain  # wraps tails to the loop start

    motif = [rng.choice(LEAD_RHYTHMS) for _ in range(2)]
    last = 4
    for bar in range(bars):
        chord = prog[bar % len(prog)]
        t0 = bar * 16 * step
        tones = [chord, chord + 2, chord + 4]
        # Bass: oom-pah, root on beats 1 and 3, fifth on 2 and 4 (style may override).
        for beat in range(4):
            deg = chord if beat % 2 == 0 else chord + 4
            length = step * spec.get("bass_len", 3)
            put(note(midi(degree_to_midi(deg, -2)), length, "tri", decay=0.12, sustain=0.6), t0 + beat * 4 * step, gains.get("bass", 0.55))
        # Chord stabs on the off-beats.
        for pos in spec.get("stabs", [2, 6, 10, 14]):
            for d in tones:
                put(note(midi(degree_to_midi(d, 0)), step * 1.2, "square", 0.25, decay=0.06, sustain=0.2), t0 + pos * step, gains.get("chords", 0.09))
        # Lead melody: a two-bar motif, varied every other phrase.
        rhythm = motif[(bar // 2) % 2] if (bar // 4) % 2 == 0 else motif[bar % 2]
        for i, pos in enumerate(rhythm):
            if rng.random() < spec.get("rest", 0.12):
                continue
            target = rng.choice(tones) if i % 2 == 0 else last + rng.choice([-1, 1, 2, -2])
            while target - last > 4:
                target -= 7
            while last - target > 4:
                target += 7
            target = max(0, min(13, target))
            last = target
            nxt = rhythm[i + 1] if i + 1 < len(rhythm) else 16
            length = max(step, (nxt - pos) * step * 0.85)
            put(note(midi(degree_to_midi(target, 1)), length, spec.get("lead", "square"), 0.5, decay=0.1, sustain=0.5), t0 + pos * step, gains.get("lead", 0.16))
        # Drums.
        for pos in range(16):
            if drums.get("k", "")[pos:pos + 1] == "x":
                put(kick(), t0 + pos * step, gains.get("kick", 0.7))
            if drums.get("s", "")[pos:pos + 1] == "x":
                put(snare(rng), t0 + pos * step, gains.get("snare", 0.35))
            hc = drums.get("h", "")[pos:pos + 1]
            if hc in ("x", "o"):
                put(hat(rng, hc == "o"), t0 + pos * step, gains.get("hat", 0.18))
        # Fill on the last bar of every 4.
        if bar % 4 == 3 and spec.get("fill", True):
            for pos in (12, 13, 14, 15):
                put(snare(rng), t0 + pos * step, gains.get("snare", 0.35) * 0.8)
    return out


MUSIC = {
    "menu": {"bpm": 112, "bars": 12, "root": 60, "scale": "major", "chords": [0, 5, 3, 4],
             "drums": {"k": "x.......x.......", "s": "....x.......x...", "h": "..x...x...x...x."}, "rest": 0.2},
    "battle": {"bpm": 150, "bars": 16, "root": 65, "scale": "major", "chords": [0, 4, 5, 3],
               "drums": {"k": "x...x...x...x...", "s": "....x.......x...", "h": "x.x.x.x.x.x.x.x."}, "rest": 0.08},
    "epic": {"bpm": 92, "bars": 8, "root": 62, "scale": "minor", "chords": [0, 5, 2, 6], "lead": "saw",
             "drums": {"k": "x.....x.x.......", "s": "........x.......", "h": "x...x...x...x..."},
             "gains": {"lead": 0.12, "bass": 0.65, "chords": 0.08}, "stabs": [0, 4, 8, 12], "bass_len": 4},
    "coop": {"bpm": 132, "bars": 12, "root": 67, "scale": "mixo", "chords": [0, 6, 3, 0],
             "drums": {"k": "x.......x.x.....", "s": "....x..x....x...", "h": "x.xxx.xxx.xxx.xx"}, "rest": 0.1},
    "final15": {"bpm": 176, "bars": 16, "root": 57, "scale": "minor", "chords": [0, 3, 4, 0],
                "drums": {"k": "x...x...x...x...", "s": "....x.......x.x.", "h": "xxxxxxxxxxxxxxxx"},
                "gains": {"hat": 0.12}, "rest": 0.05},
    "results": {"bpm": 104, "bars": 8, "root": 58, "scale": "major", "chords": [0, 3, 1, 4],
                "drums": {"k": "x.......x.......", "s": "....x.......x...", "h": "x...o...x...o..."}, "rest": 0.15},
}


def build_bgm() -> None:
    files = []
    for i, (name, spec) in enumerate(MUSIC.items()):
        track = render_track(spec, random.Random(605 + i))
        write(os.path.join(ROOT, "assets", "audio", "bgm", name + ".wav"), track, -3.0, loop=True)
        files.append(name + ".wav")
    write_credits("bgm", files, "配樂（T-605）")


# ---------------------------------------------------------------- announcer (T-605)

LINES = {
    "three": [("T", 0.08), ("r", 0.07), ("i", 0.3)],
    "two": [("t", 0.08), ("u", 0.32)],
    "one": [("w", 0.09), ("A", 0.2), ("n", 0.14)],
    "go": [("g", 0.07), ("o", 0.22), ("u", 0.16)],
    "victory": [("v", 0.06), ("I", 0.1), ("k", 0.07), ("t", 0.05), ("R", 0.13), ("i", 0.26)],
    "defeat": [("d", 0.06), ("I", 0.09), ("f", 0.09), ("i", 0.22), ("t", 0.07)],
    "draw": [("d", 0.06), ("r", 0.08), ("O", 0.34)],
}


def build_voice() -> None:
    files = []
    for i, (name, phones) in enumerate(LINES.items()):
        rng = random.Random(6050 + i)
        line = speak([("_", 0.03)] + phones + [("_", 0.06)], rng, (120.0, 92.0), 0.03)
        write(os.path.join(ROOT, "assets", "audio", "voice", name + ".wav"), line, -1.0)
        files.append(name + ".wav")
    write_credits("voice", files, "播報員語音（T-605，英文）")


# ---------------------------------------------------------------- main

BUILDERS = {"sfx": build_sfx, "bgm": build_bgm, "voice": build_voice}


def main(argv: list[str]) -> int:
    groups = argv[1:] or ["all"]
    if "all" in groups:
        groups = list(BUILDERS)
    for group in groups:
        if group not in BUILDERS:
            print(f"unknown group {group}; known: {', '.join(BUILDERS)} or all")
            return 2
        BUILDERS[group]()
        print(f"{group}: done")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
