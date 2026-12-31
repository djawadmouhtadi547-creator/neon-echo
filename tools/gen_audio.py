#!/usr/bin/env python3
"""NEON ECHO - procedural audio generator (Python 3 standard library only).

Usage: python3 gen_audio.py [OUTPUT_DIR]      (default: ./audio)

Writes OUTPUT_DIR/music/*.wav and OUTPUT_DIR/sfx/*.wav, mono 16-bit 22050 Hz.
Music is mixed into a circular buffer, so note tails and echoes wrap from the
end of the file to its start and the loop is seamless. Output is deterministic.
"""
import math
import os
import random
import struct
import sys
import wave
from array import array

SR = 22050
TAU = 2.0 * math.pi
TABLE = 2048
MUSIC_PEAK = 0.70


# ---------------------------------------------------------------- oscillators
def hz(midi):
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


_tables = {}


def table(kind, freq):
    """Band-limited single-cycle wavetable, so high notes do not alias."""
    limit = {"sine": 1, "soft": 4, "tri": 15, "saw": 32, "square": 31}[kind]
    top = max(1, min(limit, int(SR * 0.45 / max(freq, 1.0))))
    key = (kind, top)
    if key not in _tables:
        out = [0.0] * TABLE
        for h in range(1, top + 1):
            if kind in ("square", "tri") and h % 2 == 0:
                continue
            if kind == "tri":
                amp = (1.0 if h % 4 == 1 else -1.0) / (h * h)
            elif kind == "soft":
                amp = 1.0 / (h * h)
            else:
                amp = 1.0 / h
            for i in range(TABLE):
                out[i] += amp * math.sin(TAU * h * i / TABLE)
        peak = max(abs(v) for v in out)
        _tables[key] = [v / peak for v in out]
    return _tables[key]


_notes = {}


def note(freq, dur, kind="saw", attack=0.004, decay=6.0, release=0.03,
         cut=0.0, cut_decay=0.0):
    """One enveloped note. decay is exponential per second (0 = sustained);
    cut is a low-pass cutoff in Hz (0 = open), falling at cut_decay."""
    key = (round(freq, 4), dur, kind, attack, decay, release, cut, cut_decay)
    if key in _notes:
        return _notes[key]
    n = int(dur * SR)
    tab = table(kind, freq)
    step = freq * TABLE / SR
    a = max(1, int(attack * SR))
    r = max(1, int(release * SR))
    fall = math.exp(-decay / SR)
    cfall = math.exp(-cut_decay / SR)
    coef = 1.0 - math.exp(-TAU * cut / SR) if cut else 1.0
    floor = coef * 0.12
    env, phase, low = 1.0, 0.0, 0.0
    mask = TABLE - 1
    out = [0.0] * n
    for i in range(n):
        low += coef * (tab[int(phase) & mask] - low)
        coef = max(floor, coef * cfall)
        phase += step
        g = env
        env *= fall
        if i < a:
            g *= i / a
        left = n - 1 - i
        if left < r:
            g *= left / r
        out[i] = low * g
    _notes[key] = out
    return out


def bell(freq, dur, ratio=2.76, index=2.5, decay=4.0):
    """Two-operator FM: inharmonic, metallic."""
    key = ("bell", round(freq, 4), dur, ratio, index, decay)
    if key not in _notes:
        n = int(dur * SR)
        w = TAU * freq / SR
        out = [0.0] * n
        for i in range(n):
            t = i / SR
            e = math.exp(-decay * t)
            fade = min(1.0, i / 40.0, (n - 1 - i) / 400.0)
            out[i] = e * fade * math.sin(
                w * i + index * e * math.sin(w * ratio * i))
        _notes[key] = out
    return _notes[key]


# ----------------------------------------------------------------------- drums
def kick(dur=0.28, start=150.0, end=45.0, decay=11.0):
    n = int(dur * SR)
    out, phase = [0.0] * n, 0.0
    for i in range(n):
        t = i / SR
        phase += TAU * (end + (start - end) * math.exp(-35.0 * t)) / SR
        out[i] = math.sin(phase) * math.exp(-decay * t) * min(
            1.0, i / 20.0, (n - 1 - i) / 300.0)
    return out


def noise_hit(dur, decay, seed, high=True, tone=0.0):
    rng = random.Random(seed)
    n = int(dur * SR)
    out, prev = [0.0] * n, 0.0
    for i in range(n):
        x = rng.uniform(-1.0, 1.0)
        v = (x - prev) * 0.5 if high else (x + prev) * 0.5
        prev = x
        if tone:
            v = 0.65 * v + 0.5 * math.sin(TAU * tone * i / SR)
        out[i] = v * math.exp(-decay * i / SR) * min(
            1.0, i / 8.0, (n - 1 - i) / 100.0)
    return out


# ------------------------------------------------------------------- sequencer
class Loop:
    """Circular mix buffer addressed in sixteenth-note steps."""

    def __init__(self, bpm, bars):
        self.step = int(round(SR * 60.0 / bpm / 4.0))
        self.steps = bars * 16
        self.n = self.step * self.steps
        self.buf = [0.0] * self.n
        self.sec = self.step / SR

    def add(self, step, snd, gain):
        buf, n = self.buf, self.n
        pos = int(step * self.step) % n
        done = 0
        while done < len(snd):
            m = min(len(snd) - done, n - pos)
            buf[pos:pos + m] = [
                b + gain * s
                for b, s in zip(buf[pos:pos + m], snd[done:done + m])]
            done += m
            pos = 0

    def echo(self, steps, feedback, repeats):
        """Feed-forward echo taps, wrapped around the loop point."""
        dry, wet = self.buf, self.buf[:]
        for k in range(1, repeats + 1):
            d = int(steps * self.step * k) % self.n
            g = feedback ** k
            shifted = dry[-d:] + dry[:-d] if d else dry
            wet = [w + g * s for w, s in zip(wet, shifted)]
        self.buf = wet

    def drone(self, freq, gain, kind="sine", lfo_cycles=0, depth=0.0):
        """Endless tone, tuned to a whole number of cycles per loop."""
        cycles = max(1, int(round(freq * self.n / SR)))
        tab, mask = table(kind, freq), TABLE - 1
        step = cycles * TABLE / self.n
        lfo = TAU * lfo_cycles / self.n
        buf = self.buf
        for i in range(self.n):
            g = gain * (1.0 - depth * (0.5 + 0.5 * math.cos(lfo * i)))
            buf[i] += g * tab[int(i * step) & mask]

    def wind(self, gain, seed, swells, cut):
        """Low-passed noise; its end is cross-faded into its start."""
        rng = random.Random(seed)
        fade = SR
        coef = 1.0 - math.exp(-TAU * cut / SR)
        a = b = 0.0
        raw = []
        for _ in range(self.n + fade):
            a += coef * (rng.uniform(-1.0, 1.0) - a)
            b += coef * (a - b)
            raw.append(b)
        for i in range(fade):
            x = i / fade
            raw[i] = (raw[i] * math.sqrt(x)
                      + raw[self.n + i] * math.sqrt(1.0 - x))
        peak = max(abs(v) for v in raw)
        w = TAU * swells / self.n
        for i in range(self.n):
            self.buf[i] += (gain * raw[i] / peak
                            * (0.55 - 0.45 * math.cos(w * i)))

    def pad(self, bar, bars, notes, gain, cut, kind="saw"):
        dur = bars * 16 * self.sec
        for m in notes:
            for det in (0.9965, 1.0035):
                self.add(bar * 16, note(hz(m) * det, dur * 1.25, kind,
                                        dur * 0.3, 0.0, dur * 0.3, cut), gain)


# ----------------------------------------------------------------------- music
def m_menu():
    """Slow, mysterious: wide pads and a lonely echoing motif (A minor)."""
    L = Loop(84, 8)
    chords = [(45, 57, 60, 64), (41, 53, 57, 64),
              (38, 57, 62, 65), (40, 56, 59, 64)]
    for i, c in enumerate(chords):
        L.pad(i * 2, 2, c[1:], 0.085, 900)
        for s in (0, 14, 16, 26):
            L.add(i * 32 + s, note(hz(c[0]), 0.9, "saw", 0.01, 2.5, 0.1,
                                   420, 2.0), 0.34)
    motif = [(0, 76), (6, 72), (12, 71), (20, 69), (32, 72), (38, 69),
             (44, 65), (64, 74), (70, 77), (76, 76), (84, 74), (96, 71),
             (104, 68), (112, 71), (120, 64)]
    for s, m in motif:
        L.add(s, note(hz(m), 1.4, "tri", 0.008, 2.6, 0.2), 0.24)
    L.echo(3, 0.45, 4)
    for s in range(0, L.steps, 16):
        L.add(s, kick(0.4, 90, 40, 7), 0.42)
    return L.buf


def m_world1():
    """City of Sparks: fast, bright arpeggio over four-on-the-floor."""
    L = Loop(140, 12)
    prog = [(45, 0, 3, 7), (41, 0, 4, 7), (48, 0, 4, 7), (43, 0, 4, 7)] * 2
    prog += [(38, 0, 3, 7), (45, 0, 3, 7), (41, 0, 4, 7), (40, 0, 4, 7)]
    shapes = [(0, 1, 2, 3, 2, 1, 2, 3), (3, 2, 1, 0, 1, 2, 3, 4),
              (0, 2, 4, 3, 1, 3, 2, 4)]
    for bar, (root, a, b, c) in enumerate(prog):
        tones = [a, b, c, a + 12, b + 12]
        shape = shapes[bar // 4]
        for s in range(16):
            m = root + 24 + tones[shape[s % 8]]
            L.add(bar * 16 + s, note(hz(m), 0.26, "square", 0.002, 13, 0.03,
                                     3800, 7), 0.26 if s % 4 == 0 else 0.18)
    lead = [(0, 76), (3, 79), (6, 81), (16, 77), (22, 76), (32, 79), (35, 76),
            (38, 72), (48, 74), (54, 71)]
    for s, m in lead:
        L.add(64 + s, note(hz(m), 0.6, "saw", 0.006, 4, 0.08, 2600, 3), 0.17)
    L.echo(3, 0.35, 3)
    k, hat = kick(), noise_hit(0.05, 70, "hat1")
    clap = noise_hit(0.16, 24, "clap1", tone=190)
    for bar, (root, *_rest) in enumerate(prog):
        for s in range(16):
            at = bar * 16 + s
            if s % 4 == 0:
                L.add(at, k, 0.62)
            else:
                L.add(at, note(hz(root - 12 if s % 4 != 2 else root), 0.13,
                               "saw", 0.003, 7, 0.02, 700, 5), 0.42)
            if s % 4 == 2:
                L.add(at, hat, 0.24)
            if s in (4, 12):
                L.add(at, clap, 0.28)
    return L.buf


def m_world2():
    """Factory of Mirrors: metallic FM bells, each phrase mirrored back."""
    L = Loop(100, 8)
    phrase = [(0, 74), (3, 77), (6, 81), (10, 80), (14, 77), (19, 75),
              (22, 74), (27, 69)]
    for block in range(4):
        shift = (0, 0, -2, 1)[block]
        for s, m in phrase:
            at = s if block % 2 == 0 else 30 - s
            L.add(block * 32 + at, bell(hz(m + shift), 1.1), 0.26)
    for bar, root in enumerate((38, 38, 41, 39, 38, 38, 36, 39)):
        for s in (0, 3, 6, 11):
            L.add(bar * 16 + s, note(hz(root), 0.34, "square", 0.004, 6, 0.04,
                                     480, 4), 0.36)
    L.echo(3, 0.55, 5)
    k, hat = kick(0.3, 130, 42, 9), noise_hit(0.04, 90, "hat2")
    clank = [0.6 * a + 0.4 * b for a, b in
             zip(bell(311, 0.4, 3.53, 5, 12), noise_hit(0.4, 18, "clank"))]
    for bar in range(8):
        for s in (0, 7, 10):
            L.add(bar * 16 + s, k, 0.58)
        for s in (4, 12):
            L.add(bar * 16 + s, clank, 0.34)
        for s in range(2, 16, 4):
            L.add(bar * 16 + s, hat, 0.2)
    return L.buf


def m_world3():
    """Wire Towers: airy pads, wind and light high plucks (lydian)."""
    L = Loop(90, 8)
    chords = [(65, 69, 72, 76), (67, 71, 74, 79),
              (64, 67, 71, 74), (62, 69, 72, 77)]
    for i, c in enumerate(chords):
        L.pad(i * 2, 2, c, 0.06, 1500, "tri")
        L.add(i * 32, note(hz(c[0] - 24), 4.5, "soft", 0.4, 0.4, 0.8), 0.22)
        order = (0, 2, 1, 3, 2, 3, 1, 2, 0, 3)
        for j, idx in enumerate(order):
            L.add(i * 32 + j * 3 + (j // 5), note(
                hz(c[idx] + 12), 0.8, "tri", 0.003, 5.5, 0.1), 0.17)
    L.echo(4, 0.5, 4)
    L.wind(0.17, "wind3", 3, 700)
    tick, soft = noise_hit(0.03, 120, "tick3"), kick(0.25, 85, 50, 12)
    for s in range(0, L.steps, 2):
        L.add(s, tick, 0.13 if s % 8 == 4 else 0.06)
    for bar in range(8):
        L.add(bar * 16, soft, 0.28)
        L.add(bar * 16 + 10, soft, 0.18)
    return L.buf


def m_world4():
    """Depths of the Void: heavy beating drones and a slow heartbeat."""
    L = Loop(64, 6)
    for f, g, kind, cyc, dep in (
            (36.7, 0.26, "saw", 3, 0.5), (37.1, 0.22, "saw", 2, 0.6),
            (73.4, 0.20, "soft", 5, 0.7), (110.0, 0.09, "soft", 4, 0.9),
            (155.6, 0.05, "sine", 7, 1.0)):
        L.drone(f, g, kind, cyc, dep)
    # A dark low-pass over the drones; the first pass only warms the filter up
    # so its state at the loop point matches on both sides.
    coef, low = 1.0 - math.exp(-TAU * 420 / SR), 0.0
    for v in L.buf[-SR:]:
        low += coef * (v - low)
    for i, v in enumerate(L.buf):
        low += coef * (v - low)
        L.buf[i] = low * 1.25
    L.wind(0.12, "void4", 2, 300)
    tones = Loop(64, 6)
    for s, m in ((6, 62), (22, 63), (40, 57), (54, 68), (70, 62), (84, 56)):
        tones.add(s, bell(hz(m), 2.6, 1.41, 1.6, 1.5), 0.15)
    tones.echo(5, 0.6, 5)
    L.buf = [a + b for a, b in zip(L.buf, tones.buf)]
    thump = kick(0.7, 75, 31, 5)
    for bar in range(6):
        L.add(bar * 16, thump, 0.62)
        L.add(bar * 16 + 2.5, thump, 0.36)
    return L.buf


def m_world5():
    """Mind of the Machine: clockwork ticks and an interlocking 5-step gear."""
    L = Loop(126, 12)
    gear = (64, 71, 67, 70, 76)
    roots = (40, 40, 43, 43, 36, 36, 41, 41, 40, 40, 46, 47)
    for s in range(L.steps):
        root = roots[s // 16]
        if s % 5 in (0, 2, 3):
            m = gear[s % 5] + (12 if (s // 5) % 4 == 3 else 0) + root - 40
            L.add(s, note(hz(m), 0.16, "square", 0.001, 20, 0.02, 3000, 10),
                  0.2)
        if s % 16 in (0, 3, 8, 11, 14):
            L.add(s, note(hz(root - 12), 0.2, "saw", 0.002, 8, 0.02, 650, 6),
                  0.46)
    L.echo(2, 0.3, 3)
    tick = bell(2300, 0.05, 1.83, 2, 90)
    tock = bell(1500, 0.06, 1.83, 2, 80)
    ratchet = noise_hit(0.025, 160, "ratchet")
    k, stamp = kick(0.22, 160, 48, 14), noise_hit(0.2, 26, "stamp", False, 95)
    for s in range(0, L.steps, 4):
        L.add(s, tick if s % 8 == 0 else tock, 0.32)
        L.add(s, k, 0.5)
        if s % 8 == 4:
            L.add(s, stamp, 0.4)
    for s in range(L.steps):
        if s % 16 in (2, 6, 7, 10, 13, 14, 15):
            L.add(s, ratchet, 0.24)
    return L.buf


def m_boss():
    """Fast and tense: driving bass, chromatic stabs, double-time drums."""
    L = Loop(165, 16)
    roots = (40, 40, 41, 40, 40, 40, 43, 42, 45, 45, 46, 45, 41, 41, 42, 47)
    pattern = (0, 0, 12, 0, 0, 13, 0, 12, 0, 0, 12, 0, 6, 0, 13, 11)
    siren = (76, 77, 76, 82, 81, 77, 76, 71)
    for bar, root in enumerate(roots):
        for s in range(16):
            L.add(bar * 16 + s, note(hz(root - 12 + pattern[s]), 0.12, "saw",
                                     0.002, 8, 0.015, 1100, 7), 0.42)
        for s in (0, 6, 12) if bar % 2 == 0 else (0, 3, 6, 10, 14):
            for iv in (12, 18, 23):
                L.add(bar * 16 + s, note(hz(root + iv), 0.2, "square", 0.002,
                                         11, 0.03, 2400, 6), 0.1)
        if bar >= 8:
            for j in range(4):
                m = siren[(bar * 4 + j) % 8] + (root - 40) % 7
                L.add(bar * 16 + j * 4, note(hz(m), 0.34, "saw", 0.01, 4,
                                             0.05, 3000, 2), 0.16)
    L.echo(3, 0.25, 2)
    k = kick(0.2, 180, 50, 15)
    snare = noise_hit(0.15, 24, "snare", tone=185)
    hat = noise_hit(0.035, 100, "hatb")
    for bar in range(16):
        for s in (0, 3, 6, 8, 11):
            L.add(bar * 16 + s, k, 0.6)
        fill = (4, 12, 13, 14, 15) if bar % 4 == 3 else (4, 12)
        for s in fill:
            L.add(bar * 16 + s, snare, 0.38)
        for s in range(0, 16, 2):
            L.add(bar * 16 + s, hat, 0.2)
    return L.buf


# --------------------------------------------------------------- sound effects
def sweep(dur, f0, f1, kind="square", decay=6.0, curve=1.0, noise=0.0,
          vib=0.0, vib_hz=0.0, seed="s"):
    """Pitch sweep f0 -> f1 with optional noise and vibrato."""
    rng = random.Random(seed)
    n = int(dur * SR)
    tab, mask = table(kind, max(f0, f1)), TABLE - 1
    out, phase = [0.0] * n, 0.0
    for i in range(n):
        t, x = i / SR, i / n
        f = f0 * (f1 / f0) ** (x ** curve)
        if vib:
            f *= 1.0 + vib * math.sin(TAU * vib_hz * t)
        phase += f * TABLE / SR
        v = tab[int(phase) & mask]
        if noise:
            v = v * (1.0 - noise) + rng.uniform(-1.0, 1.0) * noise
        out[i] = v * math.exp(-decay * t)
    return out


def whoosh(dur, c0, c1, seed):
    """Noise through a moving low-pass, swelling then fading."""
    rng = random.Random(seed)
    n = int(dur * SR)
    out, a, b = [0.0] * n, 0.0, 0.0
    for i in range(n):
        x = i / n
        coef = 1.0 - math.exp(-TAU * c0 * (c1 / c0) ** x / SR)
        a += coef * (rng.uniform(-1.0, 1.0) - a)
        b += 0.15 * coef * (a - b)
        out[i] = (a - b) * math.sin(math.pi * x ** 0.6)
    return out


def layer(*parts):
    """Mix (delay_seconds, gain, samples) parts, each brought to peak 1."""
    size = max(int(d * SR) + len(s) for d, _g, s in parts)
    out = [0.0] * size
    for d, g, s in parts:
        peak = max(abs(v) for v in s) or 1.0
        o = int(d * SR)
        for i, v in enumerate(s):
            out[o + i] += v * g / peak
    return out


def melody(notes, gap, dur, kind="tri", decay=9.0):
    return layer(*[(i * gap, 1.0, note(hz(m), dur, kind, 0.003, decay, 0.03))
                   for i, m in enumerate(notes)])


def make_sfx():
    """name -> (peak level, samples)"""
    return {
        "jump": (0.50, sweep(0.16, 260, 620, "square", 9, 0.7)),
        "double_jump": (0.50, layer(
            (0, 1, sweep(0.12, 380, 820, "square", 10, 0.7)),
            (0.07, 0.8, sweep(0.16, 620, 1300, "tri", 10, 0.7)))),
        "wall_jump": (0.52, layer(
            (0, 0.6, noise_hit(0.06, 50, "wj", False)),
            (0.01, 1, sweep(0.17, 210, 700, "square", 9, 0.6)))),
        "dash": (0.55, layer(
            (0, 1, whoosh(0.24, 5000, 500, "dash")),
            (0, 0.5, sweep(0.2, 900, 160, "saw", 8)))),
        "grapple": (0.52, layer(
            (0, 1, sweep(0.16, 500, 1900, "saw", 5, vib=0.06, vib_hz=60)),
            (0.15, 0.9, bell(1250, 0.14, 2.3, 3, 22)))),
        "land": (0.45, layer(
            (0, 1, kick(0.11, 140, 60, 26)),
            (0, 0.35, noise_hit(0.05, 60, "land", False)))),
        "death": (0.68, layer(
            (0, 1, sweep(0.42, 700, 60, "square", 5, 0.6, 0.25, seed="d")),
            (0, 0.8, noise_hit(0.25, 14, "death")),
            (0.03, 0.7, kick(0.35, 170, 38, 8)))),
        "retry": (0.42, layer(
            (0, 0.5, whoosh(0.18, 400, 5000, "retry")),
            (0.03, 1, sweep(0.18, 220, 880, "tri", 6)))),
        "gem": (0.50, melody((83, 88, 95), 0.065, 0.35, "tri", 9)),
        "checkpoint": (0.50, melody((69, 76, 81), 0.09, 0.38, "square", 9)),
        "warning": (0.55, layer(
            (0, 1, note(hz(81), 0.08, "square", 0.002, 4, 0.02)),
            (0.12, 1, note(hz(81), 0.1, "square", 0.002, 4, 0.02)))),
        "trap": (0.62, layer(
            (0, 1, bell(420, 0.28, 3.17, 6, 14)),
            (0, 0.8, noise_hit(0.12, 30, "trap")),
            (0, 0.7, kick(0.2, 200, 60, 16)))),
        "boss_hit": (0.65, layer(
            (0, 1, kick(0.3, 240, 48, 11)),
            (0, 0.7, sweep(0.22, 520, 110, "saw", 9, noise=0.2, seed="bh")),
            (0, 0.5, bell(210, 0.3, 1.41, 5, 12)))),
        "boss_phase": (0.70, layer(
            (0, 1, sweep(0.78, 55, 330, "saw", 1, 1.6, vib=0.05, vib_hz=17)),
            (0, 0.5, whoosh(0.78, 300, 5000, "phase")),
            (0.45, 0.8, kick(0.33, 160, 34, 7)))),
        "launch": (0.58, layer(
            (0, 1, sweep(0.32, 160, 1150, "saw", 5, 0.55)),
            (0, 0.6, kick(0.14, 220, 70, 20)))),
        "button": (0.48, layer(
            (0, 0.7, noise_hit(0.03, 110, "button", False)),
            (0, 1, note(hz(64), 0.06, "square", 0.001, 25, 0.02)),
            (0.055, 1, note(hz(71), 0.08, "square", 0.001, 22, 0.02)))),
        "portal": (0.55, layer(
            (0, 1, sweep(0.5, 240, 980, "tri", 3, vib=0.12, vib_hz=13)),
            (0.05, 0.6, sweep(0.5, 980, 240, "soft", 3, vib=0.1, vib_hz=9)),
            (0, 0.35, whoosh(0.5, 800, 4500, "portal")))),
        "echo_near": (0.45, layer(
            (0, 1, sweep(0.6, 96, 88, "saw", 2.5, vib=0.03, vib_hz=8)),
            (0, 0.7, sweep(0.6, 101, 94, "saw", 2.5)),
            (0.1, 0.35, bell(740, 0.5, 1.06, 2, 7)))),
        "win": (0.58, melody((69, 73, 76, 81, 85), 0.085, 0.42, "square", 7)),
        "ui_move": (0.32, note(hz(76), 0.05, "tri", 0.002, 30, 0.02)),
        "ui_select": (0.42, melody((76, 83), 0.05, 0.12, "tri", 16)),
        "hurt": (0.58, layer(
            (0, 1, sweep(0.22, 420, 130, "saw", 8, noise=0.25, seed="hurt")),
            (0, 0.6, kick(0.15, 170, 60, 18)))),
        "break": (0.62, layer(
            (0, 1, noise_hit(0.3, 13, "br1", False)),
            (0.04, 0.6, noise_hit(0.18, 22, "br2")),
            (0.09, 0.5, bell(530, 0.2, 2.1, 5, 20)),
            (0, 0.8, kick(0.2, 130, 45, 14)))),
    }


# ---------------------------------------------------------------------- output
def finish_loop(buf):
    """Remove DC, gently saturate and normalise, without breaking the loop."""
    dc = sum(buf) / len(buf)
    peak = max(abs(v - dc) for v in buf) or 1.0
    out = [math.tanh(1.5 * (v - dc) / peak) for v in buf]
    peak = max(abs(v) for v in out) or 1.0
    return [v * MUSIC_PEAK / peak for v in out]


def finish_sfx(buf, level):
    """Normalise and fade both edges so a one-shot never clicks."""
    peak = max(abs(v) for v in buf) or 1.0
    n = len(buf)
    fin, fout = 22, min(330, n // 4)
    return [v * level / peak * min(1.0, i / fin, (n - 1 - i) / fout)
            for i, v in enumerate(buf)]


def write_wav(path, samples, loop=False):
    data = array("h", (int(max(-1.0, min(1.0, v)) * 32767) for v in samples))
    if sys.byteorder == "big":
        data.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    if loop:  # standard 'smpl' chunk: one forward loop over the whole file
        body = struct.pack("<15I", 0, 0, 1000000000 // SR, 60, 0, 0, 0, 1, 0,
                           0, 0, 0, len(samples) - 1, 0, 0)
        with open(path, "r+b") as f:
            f.seek(0, 2)
            f.write(b"smpl" + struct.pack("<I", len(body)) + body)
            size = f.tell()
            f.seek(4)
            f.write(struct.pack("<I", size - 8))


MUSIC = (("menu", m_menu), ("world1", m_world1), ("world2", m_world2),
         ("world3", m_world3), ("world4", m_world4), ("world5", m_world5),
         ("boss", m_boss))


def main(argv):
    if len(argv) > 1 and argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0
    out = argv[1].strip() if len(argv) > 1 else ""
    if not out:
        out = "audio"
        print("No output folder given, using ./audio")
    if len(argv) > 2:
        print("Ignoring extra arguments: " + " ".join(argv[2:]))
    music, sfx = os.path.join(out, "music"), os.path.join(out, "sfx")
    try:
        os.makedirs(music, exist_ok=True)
        os.makedirs(sfx, exist_ok=True)
        for name, (level, samples) in make_sfx().items():
            write_wav(os.path.join(sfx, name + ".wav"),
                      finish_sfx(samples, level))
        print("sfx done")
        for name, build in MUSIC:
            samples = finish_loop(build())
            write_wav(os.path.join(music, name + ".wav"), samples, loop=True)
            _notes.clear()
            print("music/%s.wav  %.2f s" % (name, len(samples) / SR))
    except OSError as err:
        print("Cannot write to '%s': %s" % (out, err), file=sys.stderr)
        return 1
    print("Done: " + os.path.abspath(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
