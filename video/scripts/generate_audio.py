#!/usr/bin/env python3
"""Procedural Calm Design audio synthesizer for the Unswap v0.6.2 explainer video.

Generates 48 kHz, 16-bit stereo PCM WAV stems (zero external dependencies; pure stdlib):
  - public/audio/bgm-bed.wav     (exact 76.0s warm ambient bed synced to scene arc)
  - public/audio/sfx-whoosh.wav  (0.34s silky bandpass pink-noise air sweep)
  - public/audio/sfx-click.wav   (0.07s tactile macOS Force-Touch style click)
  - public/audio/sfx-pop.wav     (0.11s muted wooden/glass pop)
  - public/audio/sfx-chime.wav   (1.05s serene glass C5-G5-D6 harmonic chime)
  - public/audio/sfx-tick.wav    (0.045s delicate matte micro-tick)

Also writes a simulated full-mix preview WAV (reading all SFX_CUES directly from
src/config/timeline.ts) so loudness, LUFS, and true-peak headroom can be verified
with ffmpeg before rendering.
"""

from __future__ import annotations

import array
import math
import random
import re
import sys
import time
import wave
from pathlib import Path
from typing import Sequence

SAMPLE_RATE = 48_000
FPS = 30
TOTAL_FRAMES = 2280
DURATION_SEC = TOTAL_FRAMES / FPS  # 76.0s exact
N_SAMPLES = int(round(DURATION_SEC * SAMPLE_RATE))  # 3,648,000 samples

VIDEO_ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = VIDEO_ROOT / "public" / "audio"
TIMELINE_TS = VIDEO_ROOT / "src" / "config" / "timeline.ts"
DEFAULT_MIX_CHECK = VIDEO_ROOT / "out" / "audio-mix-check.wav"

# Must match BGM_VOLUME & ducking curve in src/components/AudioTrack.tsx
BGM_TRACK_VOLUME = 0.72

TWO_PI = 2.0 * math.pi


def note_hz(name: str) -> float:
    """Convert scientific pitch notation (e.g. 'C3', 'F#4') to frequency in Hz."""
    semis = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    match = re.fullmatch(r"([A-G])([#b]?)(-?\d)", name)
    if not match:
        raise ValueError(f"Invalid note name: {name}")
    letter, accidental, octave_str = match.groups()
    midi = (int(octave_str) + 1) * 12 + semis[letter]
    if accidental == "#":
        midi += 1
    elif accidental == "b":
        midi -= 1
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def clamp(x: float, lo: float, hi: float) -> float:
    if x < lo:
        return lo
    if x > hi:
        return hi
    return x


def soft_clip(x: float, drive: float = 1.0) -> float:
    """Smooth gentle saturation with unity slope near zero."""
    if drive <= 0.0:
        return x
    return math.tanh(x * drive) / math.tanh(drive)


def soft_limit_buffer(
    left: array.array, right: array.array, threshold: float = 0.76, ceiling: float = 0.89
) -> None:
    """Transparent soft-knee peak limiter keeping transients silky without hard clips."""
    inv_span = 1.0 / max(1e-6, ceiling - threshold)
    for i in range(len(left)):
        lv = left[i]
        al = abs(lv)
        if al > threshold:
            lv = math.copysign(threshold + (ceiling - threshold) * math.tanh((al - threshold) * inv_span), lv)
        left[i] = lv

        rv = right[i]
        ar = abs(rv)
        if ar > threshold:
            rv = math.copysign(threshold + (ceiling - threshold) * math.tanh((ar - threshold) * inv_span), rv)
        right[i] = rv


def measure_peak_rms(left: Sequence[float], right: Sequence[float]) -> tuple[float, float]:
    peak = 0.0
    sum_sq = 0.0
    n = len(left)
    for i in range(n):
        lv = left[i]
        rv = right[i]
        a = abs(lv)
        if a > peak:
            peak = a
        b = abs(rv)
        if b > peak:
            peak = b
        sum_sq += lv * lv + rv * rv
    rms = math.sqrt(sum_sq / max(1, 2 * n))
    return peak, rms


def scale_buffer(left: array.array, right: array.array, gain: float) -> None:
    for i in range(len(left)):
        left[i] *= gain
        right[i] *= gain


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def lin_to_db(x: float) -> float:
    return 20.0 * math.log10(max(1e-12, x))


def write_wav_stereo_16(
    path: Path, left: Sequence[float], right: Sequence[float], dither_seed: int = 42
) -> None:
    """Write 48kHz 16-bit stereo PCM WAV with subtle TPDF dithering."""
    assert len(left) == len(right)
    path.parent.mkdir(parents=True, exist_ok=True)
    rng = random.Random(dither_seed)
    n = len(left)
    pcm = array.array("h", [0]) * (2 * n)
    scale = 32767.0
    for i in range(n):
        # Triangular PDF dither ±1 LSB to keep quiet fades & tails silky.
        dl = (rng.random() - rng.random()) * (0.5 / scale)
        dr = (rng.random() - rng.random()) * (0.5 / scale)
        lv = clamp(left[i] + dl, -1.0, 1.0)
        rv = clamp(right[i] + dr, -1.0, 1.0)
        pcm[2 * i] = int(round(lv * scale))
        pcm[2 * i + 1] = int(round(rv * scale))
    if sys.byteorder != "little":
        pcm.byteswap()
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())


class Biquad:
    """RBJ Audio EQ Cookbook biquad filter (direct form I)."""

    __slots__ = ("b0", "b1", "b2", "a1", "a2", "x1", "x2", "y1", "y2")

    def __init__(self) -> None:
        self.b0 = 1.0
        self.b1 = 0.0
        self.b2 = 0.0
        self.a1 = 0.0
        self.a2 = 0.0
        self.x1 = 0.0
        self.x2 = 0.0
        self.y1 = 0.0
        self.y2 = 0.0

    def set_lowpass(self, freq: float, q: float = 0.7071) -> None:
        freq = clamp(freq, 20.0, SAMPLE_RATE * 0.45)
        w0 = TWO_PI * freq / SAMPLE_RATE
        cw = math.cos(w0)
        sw = math.sin(w0)
        alpha = sw / (2.0 * q)
        a0 = 1.0 + alpha
        inv_a0 = 1.0 / a0
        self.b0 = ((1.0 - cw) * 0.5) * inv_a0
        self.b1 = (1.0 - cw) * inv_a0
        self.b2 = self.b0
        self.a1 = (-2.0 * cw) * inv_a0
        self.a2 = (1.0 - alpha) * inv_a0

    def set_highpass(self, freq: float, q: float = 0.7071) -> None:
        freq = clamp(freq, 15.0, SAMPLE_RATE * 0.45)
        w0 = TWO_PI * freq / SAMPLE_RATE
        cw = math.cos(w0)
        sw = math.sin(w0)
        alpha = sw / (2.0 * q)
        a0 = 1.0 + alpha
        inv_a0 = 1.0 / a0
        self.b0 = ((1.0 + cw) * 0.5) * inv_a0
        self.b1 = -(1.0 + cw) * inv_a0
        self.b2 = self.b0
        self.a1 = (-2.0 * cw) * inv_a0
        self.a2 = (1.0 - alpha) * inv_a0

    def set_bandpass(self, freq: float, q: float = 1.2) -> None:
        freq = clamp(freq, 40.0, SAMPLE_RATE * 0.45)
        w0 = TWO_PI * freq / SAMPLE_RATE
        cw = math.cos(w0)
        sw = math.sin(w0)
        alpha = sw / (2.0 * q)
        a0 = 1.0 + alpha
        inv_a0 = 1.0 / a0
        self.b0 = alpha * inv_a0
        self.b1 = 0.0
        self.b2 = -alpha * inv_a0
        self.a1 = (-2.0 * cw) * inv_a0
        self.a2 = (1.0 - alpha) * inv_a0

    def process(self, x: float) -> float:
        y = self.b0 * x + self.b1 * self.x1 + self.b2 * self.x2 - self.a1 * self.y1 - self.a2 * self.y2
        self.x2 = self.x1
        self.x1 = x
        self.y2 = self.y1
        self.y1 = y
        return y


def pink_noise_samples(n: int, seed: int) -> array.array:
    """Paul Kellet's refined pink-noise generator (-3 dB/oct), roughly unit RMS."""
    rng = random.Random(seed)
    out = array.array("d", [0.0]) * n
    b0 = b1 = b2 = b3 = b4 = b5 = b6 = 0.0
    for i in range(n):
        white = rng.uniform(-1.0, 1.0)
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        out[i] = pink * 0.14
    return out


def apply_stereo_reverb_clean(
    in_l: array.array,
    in_r: array.array,
    wet: float = 0.28,
    room_damp: float = 0.38,
    feedback: float = 0.78,
) -> tuple[array.array, array.array]:
    """Clean Schroeder damped stereo plate reverb with true allpass diffusion."""
    n = len(in_l)
    # Prime lengths (48 kHz) tuned for silky, metallic-free ambient tail.
    l0l, l1l, l2l, l3l = 1553, 1877, 2143, 2411
    l0r, l1r, l2r, l3r = 1609, 1933, 2207, 2477
    al0, al1 = 347, 113
    ar0, ar1 = 379, 131

    c0l, c1l, c2l, c3l = [0.0] * l0l, [0.0] * l1l, [0.0] * l2l, [0.0] * l3l
    c0r, c1r, c2r, c3r = [0.0] * l0r, [0.0] * l1r, [0.0] * l2r, [0.0] * l3r
    a0l, a1l = [0.0] * al0, [0.0] * al1
    a0r, a1r = [0.0] * ar0, [0.0] * ar1

    i0l = i1l = i2l = i3l = 0
    i0r = i1r = i2r = i3r = 0
    ia0l = ia1l = ia0r = ia1r = 0
    d0l = d1l = d2l = d3l = 0.0
    d0r = d1r = d2r = d3r = 0.0

    one_minus_damp = 1.0 - room_damp
    dry = 1.0 - wet * 0.20
    wet_scale = wet * 0.27
    ap_g = 0.50

    out_l = array.array("d", [0.0]) * n
    out_r = array.array("d", [0.0]) * n

    for i in range(n):
        xl = in_l[i]
        xr = in_r[i]
        fed_l = xl * 0.82 + xr * 0.18
        fed_r = xr * 0.82 + xl * 0.18

        y = c0l[i0l]
        d0l = y * one_minus_damp + d0l * room_damp
        c0l[i0l] = fed_l + d0l * feedback
        i0l = i0l + 1 if i0l + 1 < l0l else 0
        acc_l = y

        y = c1l[i1l]
        d1l = y * one_minus_damp + d1l * room_damp
        c1l[i1l] = fed_l + d1l * feedback
        i1l = i1l + 1 if i1l + 1 < l1l else 0
        acc_l += y

        y = c2l[i2l]
        d2l = y * one_minus_damp + d2l * room_damp
        c2l[i2l] = fed_l + d2l * feedback
        i2l = i2l + 1 if i2l + 1 < l2l else 0
        acc_l += y

        y = c3l[i3l]
        d3l = y * one_minus_damp + d3l * room_damp
        c3l[i3l] = fed_l + d3l * feedback
        i3l = i3l + 1 if i3l + 1 < l3l else 0
        acc_l += y

        y = c0r[i0r]
        d0r = y * one_minus_damp + d0r * room_damp
        c0r[i0r] = fed_r + d0r * feedback
        i0r = i0r + 1 if i0r + 1 < l0r else 0
        acc_r = y

        y = c1r[i1r]
        d1r = y * one_minus_damp + d1r * room_damp
        c1r[i1r] = fed_r + d1r * feedback
        i1r = i1r + 1 if i1r + 1 < l1r else 0
        acc_r += y

        y = c2r[i2r]
        d2r = y * one_minus_damp + d2r * room_damp
        c2r[i2r] = fed_r + d2r * feedback
        i2r = i2r + 1 if i2r + 1 < l2r else 0
        acc_r += y

        y = c3r[i3r]
        d3r = y * one_minus_damp + d3r * room_damp
        c3r[i3r] = fed_r + d3r * feedback
        i3r = i3r + 1 if i3r + 1 < l3r else 0
        acc_r += y

        d = a0l[ia0l]
        a0l[ia0l] = acc_l + d * ap_g
        acc_l = d - acc_l * ap_g
        ia0l = ia0l + 1 if ia0l + 1 < al0 else 0

        d = a1l[ia1l]
        a1l[ia1l] = acc_l + d * ap_g
        acc_l = d - acc_l * ap_g
        ia1l = ia1l + 1 if ia1l + 1 < al1 else 0

        d = a0r[ia0r]
        a0r[ia0r] = acc_r + d * ap_g
        acc_r = d - acc_r * ap_g
        ia0r = ia0r + 1 if ia0r + 1 < ar0 else 0

        d = a1r[ia1r]
        a1r[ia1r] = acc_r + d * ap_g
        acc_r = d - acc_r * ap_g
        ia1r = ia1r + 1 if ia1r + 1 < ar1 else 0

        out_l[i] = xl * dry + acc_l * wet_scale
        out_r[i] = xr * dry + acc_r * wet_scale

    return out_l, out_r


def synth_whoosh() -> tuple[array.array, array.array]:
    """Silky bandpass pink-noise air sweep (~0.34s) for scene transitions."""
    dur = 0.34
    n = int(round(dur * SAMPLE_RATE))
    noise_l = pink_noise_samples(n, seed=101)
    noise_r = pink_noise_samples(n, seed=202)
    bp_l = Biquad()
    bp_r = Biquad()
    lp_l = Biquad()
    lp_r = Biquad()
    lp_l.set_lowpass(2900.0, 0.7)
    lp_r.set_lowpass(2900.0, 0.7)

    out_l = array.array("d", [0.0]) * n
    out_r = array.array("d", [0.0]) * n

    for i in range(n):
        t = i / (n - 1)
        # Smooth asymmetric raised-cosine air swell peaking near 42%.
        shaped_t = t ** 0.85
        env = math.sin(math.pi * shaped_t) ** 1.65
        # Gentle upward-then-downward filter arc for calm air motion.
        sweep = math.sin(math.pi * (t ** 0.8))
        fc = 240.0 + 1180.0 * sweep
        if (i & 15) == 0:
            bp_l.set_bandpass(fc, q=1.05)
            bp_r.set_bandpass(fc * 1.07, q=1.05)
        # Gentle stereo breeze panning left-center -> right-center.
        pan = -0.30 + 0.60 * t
        gl = math.cos((pan + 1.0) * math.pi * 0.25)
        gr = math.sin((pan + 1.0) * math.pi * 0.25)
        sl = lp_l.process(bp_l.process(noise_l[i])) * env * gl * 2.2
        sr = lp_r.process(bp_r.process(noise_r[i])) * env * gr * 2.2
        out_l[i] = sl
        out_r[i] = sr

    peak, _ = measure_peak_rms(out_l, out_r)
    if peak > 0:
        scale_buffer(out_l, out_r, 0.85 / peak)
    return out_l, out_r


def synth_click() -> tuple[array.array, array.array]:
    """Crisp tactile macOS Force-Touch style glass click (~0.07s)."""
    dur = 0.07
    n = int(round(dur * SAMPLE_RATE))
    noise = pink_noise_samples(n, seed=303)
    bp = Biquad()
    bp.set_bandpass(2850.0, q=2.2)

    out_l = array.array("d", [0.0]) * n
    out_r = array.array("d", [0.0]) * n

    body_phase = 0.0
    ping_phase = 0.0
    reb_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Subtle 0.4ms ramp eliminates DC pop.
        att = min(1.0, t / 0.0005)
        # Warm low tactile thud (215 -> 92 Hz).
        body_f = 92.0 + 123.0 * math.exp(-t / 0.008)
        body_phase += TWO_PI * body_f / SAMPLE_RATE
        body = math.sin(body_phase) * math.exp(-t / 0.011) * 0.70
        # Crisp glass resonant tap.
        ping_phase += TWO_PI * 2450.0 / SAMPLE_RATE
        ping = math.sin(ping_phase) * math.exp(-t / 0.0028) * 0.34
        # Micro air snap.
        snap = bp.process(noise[i]) * math.exp(-t / 0.0024) * 0.85
        # Ultra-soft secondary haptic release tap at 16ms.
        reb = 0.0
        if t >= 0.016:
            tr = t - 0.016
            reb_f = 135.0 + 95.0 * math.exp(-tr / 0.005)
            reb_phase += TWO_PI * reb_f / SAMPLE_RATE
            reb = math.sin(reb_phase) * math.exp(-tr / 0.0065) * 0.22
        # Clean tail taper on last 8ms.
        tail = min(1.0, (dur - t) / 0.008) if t > dur - 0.008 else 1.0
        val = (body + ping + snap + reb) * att * tail
        out_l[i] = val * 0.98
        out_r[i] = val * 1.00

    peak, _ = measure_peak_rms(out_l, out_r)
    if peak > 0:
        scale_buffer(out_l, out_r, 0.90 / peak)
    return out_l, out_r


def synth_pop() -> tuple[array.array, array.array]:
    """Soft muted wooden/glass pop (~0.11s) for chapter numerals & pills."""
    dur = 0.11
    n = int(round(dur * SAMPLE_RATE))
    out_l = array.array("d", [0.0]) * n
    out_r = array.array("d", [0.0]) * n
    phase = 0.0
    phase2 = 0.0
    wood_phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        att = 0.5 * (1.0 - math.cos(math.pi * min(1.0, t / 0.0038)))
        # Smooth upward pitch glide settling into calm resonant tone (G4 ~ 392 Hz).
        freq = 250.0 + 185.0 * (1.0 - math.exp(-t / 0.014))
        phase += TWO_PI * freq / SAMPLE_RATE
        phase2 += TWO_PI * (freq * 2.0) / SAMPLE_RATE
        wood_phase += TWO_PI * 1046.5 / SAMPLE_RATE
        env = math.exp(-t / 0.026)
        env2 = math.exp(-t / 0.012)
        wood = math.sin(wood_phase) * math.exp(-t / 0.0055) * 0.16
        tail = min(1.0, (dur - t) / 0.015) if t > dur - 0.015 else 1.0
        val = (math.sin(phase) * 0.86 + math.sin(phase2) * 0.18 * (env2 / max(1e-6, env)) + wood) * env * att * tail
        out_l[i] = val * 0.99
        out_r[i] = val * 1.00

    lp_l, lp_r = Biquad(), Biquad()
    lp_l.set_lowpass(2400.0, 0.707)
    lp_r.set_lowpass(2400.0, 0.707)
    for i in range(n):
        out_l[i] = lp_l.process(out_l[i])
        out_r[i] = lp_r.process(out_r[i])

    peak, _ = measure_peak_rms(out_l, out_r)
    if peak > 0:
        scale_buffer(out_l, out_r, 0.89 / peak)
    return out_l, out_r


def synth_tick() -> tuple[array.array, array.array]:
    """Delicate matte mechanical micro-tick (~0.045s) for nodes & checklist steps."""
    dur = 0.045
    n = int(round(dur * SAMPLE_RATE))
    noise = pink_noise_samples(n, seed=404)
    bp = Biquad()
    bp.set_bandpass(2350.0, q=2.8)
    out_l = array.array("d", [0.0]) * n
    out_r = array.array("d", [0.0]) * n

    p_hi = 0.0
    p_lo = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        att = min(1.0, t / 0.0006)
        p_hi += TWO_PI * 1680.0 / SAMPLE_RATE
        p_lo += TWO_PI * 640.0 / SAMPLE_RATE
        hi = math.sin(p_hi) * math.exp(-t / 0.0045) * 0.45
        lo = math.sin(p_lo) * math.exp(-t / 0.0085) * 0.36
        air = bp.process(noise[i]) * math.exp(-t / 0.0022) * 0.70
        tail = min(1.0, (dur - t) / 0.006) if t > dur - 0.006 else 1.0
        val = (hi + lo + air) * att * tail
        out_l[i] = val
        out_r[i] = val * 0.96

    peak, _ = measure_peak_rms(out_l, out_r)
    if peak > 0:
        scale_buffer(out_l, out_r, 0.86 / peak)
    return out_l, out_r


def synth_chime() -> tuple[array.array, array.array]:
    """Serene harmonic glass chime (C5 -> G5 + whisper D6 halo, ~1.05s).

    Tuned specifically to Cmaj9 so all three chime cues (f368, f1266, f2168)
    bloom harmonically inside the ambient bed.
    """
    dur = 1.05
    n = int(round(dur * SAMPLE_RATE))
    dry_l = array.array("d", [0.0]) * n
    dry_r = array.array("d", [0.0]) * n

    notes = [
        # (start_s, freq, amp, decay_s, pan)
        (0.000, note_hz("C5"), 0.56, 0.34, -0.22),
        (0.000, note_hz("E5"), 0.14, 0.24, 0.04),
        (0.072, note_hz("G5"), 0.48, 0.36, 0.22),
        (0.135, note_hz("D6"), 0.16, 0.26, 0.00),
    ]
    for start_s, freq, amp, decay_s, pan in notes:
        i0 = int(round(start_s * SAMPLE_RATE))
        gl = math.cos((pan + 1.0) * math.pi * 0.25)
        gr = math.sin((pan + 1.0) * math.pi * 0.25)
        p1 = p2 = p3 = 0.0
        w1 = TWO_PI * freq / SAMPLE_RATE
        w2 = TWO_PI * (freq * 2.0) / SAMPLE_RATE
        w3 = TWO_PI * (freq * 3.0) / SAMPLE_RATE
        for i in range(i0, n):
            t = (i - i0) / SAMPLE_RATE
            att = 0.5 * (1.0 - math.cos(math.pi * min(1.0, t / 0.009)))
            e1 = math.exp(-t / decay_s)
            e2 = math.exp(-t / (decay_s * 0.42))
            e3 = math.exp(-t / (decay_s * 0.16))
            s = (math.sin(p1) * e1 + 0.14 * math.sin(p2) * e2 + 0.03 * math.sin(p3) * e3) * amp * att
            dry_l[i] += s * gl
            dry_r[i] += s * gr
            p1 += w1
            p2 += w2
            p3 += w3

    out_l, out_r = apply_stereo_reverb_clean(dry_l, dry_r, wet=0.36, room_damp=0.45, feedback=0.72)

    # Graceful fade-out over the last 180ms so the tail reaches exact zero.
    fade_n = int(round(0.18 * SAMPLE_RATE))
    for k in range(fade_n):
        idx = n - fade_n + k
        g = 0.5 * (1.0 + math.cos(math.pi * (k / max(1, fade_n - 1))))
        out_l[idx] *= g
        out_r[idx] *= g

    peak, _ = measure_peak_rms(out_l, out_r)
    if peak > 0:
        scale_buffer(out_l, out_r, 0.90 / peak)
    return out_l, out_r


def synth_bgm_bed() -> tuple[array.array, array.array]:
    """Compose and render the exact 76.0s Calm Design ambient bed.

    Chord progression synced directly to all 6 scenes; every SFX chime cue
    (12.27s, 42.20s, 72.27s) lands squarely on Cmaj9 for harmonic lock.
    """
    pad_l = array.array("d", [0.0]) * N_SAMPLES
    pad_r = array.array("d", [0.0]) * N_SAMPLES
    bass_l = array.array("d", [0.0]) * N_SAMPLES
    bass_r = array.array("d", [0.0]) * N_SAMPLES
    arp_l = array.array("d", [0.0]) * N_SAMPLES
    arp_r = array.array("d", [0.0]) * N_SAMPLES

    # (start_s, end_s, bass_note, pad_notes, arp_notes, arp_density, pad_level)
    chords = [
        # Scene 01 — Hook (0.0 .. 11.0s): thoughtful, quiet open space
        (0.0, 5.5, "A2", ("A2", "E3", "G3", "B3", "C4"), ("E4", "B4", "C5", "G4"), 0.55, 0.80),
        (5.5, 11.0, "F2", ("F2", "C3", "E3", "G3", "A3"), ("C4", "G4", "A4", "E4"), 0.62, 0.86),
        # Scene 02 — Meet Unswap (11.0 .. 22.0s): warm emerald reveal (chime @ 12.27s!)
        (11.0, 16.5, "C2", ("C3", "G3", "B3", "D4", "E4"), ("G4", "D5", "E5", "B4", "C5"), 0.85, 1.00),
        (16.5, 22.0, "F2", ("F2", "C3", "E3", "G3", "A3"), ("A4", "E5", "G4", "C5"), 0.88, 0.96),
        # Scene 03 — Process Guardian (22.0 .. 37.0s): calm analytical flow
        (22.0, 27.0, "A2", ("A2", "E3", "G3", "B3", "C4"), ("E4", "C5", "G4", "B4"), 0.92, 0.95),
        (27.0, 32.0, "F2", ("F2", "C3", "E3", "G3", "A3"), ("C5", "G4", "A4", "E5"), 0.92, 0.96),
        (32.0, 37.0, "C2", ("C3", "G3", "B3", "D4", "E4"), ("G4", "D5", "B4", "E5"), 0.90, 0.98),
        # Scene 04 — Safety Pipeline (37.0 .. 50.0s): architectural clarity (chime @ 42.20s!)
        (37.0, 41.0, "D2", ("D3", "A3", "C4", "E4", "F4"), ("A4", "E5", "C5", "F4"), 0.95, 0.95),
        (41.0, 45.5, "C2", ("C3", "G3", "B3", "D4", "E4"), ("G4", "B4", "D5", "E5"), 0.88, 1.02),
        (45.5, 50.0, "E2", ("E3", "B3", "D4", "G4", "A4"), ("B4", "D5", "A4", "G4"), 0.80, 0.94),
        # Scene 05 — Caches & Memory (50.0 .. 63.0s): grounded reassurance
        (50.0, 55.0, "F2", ("F2", "C3", "E3", "G3", "A3"), ("C5", "E5", "G4", "A4"), 0.86, 0.96),
        (55.0, 59.0, "D2", ("D3", "A3", "C4", "E4", "F4"), ("A4", "C5", "E5", "F4"), 0.78, 0.90),
        (59.0, 63.0, "G2", ("G2", "D3", "F3", "A3", "C4"), ("D4", "A4", "C5", "G4"), 0.78, 0.94),
        # Scene 06 — CLI & Outro (63.0 .. 76.0s): serene home resolution (chime @ 72.27s!)
        (63.0, 68.0, "A2", ("A2", "E3", "G3", "B3", "C4"), ("E4", "G4", "B4", "C5"), 0.70, 0.90),
        (68.0, 71.0, "F2", ("F2", "C3", "E3", "G3", "A3"), ("C5", "G4", "E4"), 0.50, 0.92),
        (71.0, 76.0, "C2", ("C3", "G3", "B3", "D4", "E4", "G4"), ("G4", "D5", "E5"), 0.30, 1.00),
    ]

    # 1. Warm analog detuned stereo pad (band-limited additive saw-warmth, crossfaded)
    xfade = 1.6
    detune_ratios = (0.9977, 1.0023)  # ~ ±4 cents lush analog chorus width
    rng = random.Random(20261223)

    for start_s, end_s, _bass, notes, _arp, _dens, level in chords:
        s0 = max(0.0, start_s - (xfade * 0.5 if start_s > 0 else 0.0))
        s1 = min(DURATION_SEC, end_s + (xfade * 0.5 if end_s < DURATION_SEC else 0.0))
        i0 = int(round(s0 * SAMPLE_RATE))
        i1 = int(round(s1 * SAMPLE_RATE))
        fade_in_n = max(1, int(round((xfade if start_s > 0 else 0.25) * SAMPLE_RATE)))
        fade_out_n = max(1, int(round((xfade if end_s < DURATION_SEC else 0.25) * SAMPLE_RATE)))

        note_gain = level * (0.20 / math.sqrt(len(notes)))
        for n_idx, note_name in enumerate(notes):
            base_f = note_hz(note_name)
            pan = -0.58 + 1.16 * (n_idx / max(1, len(notes) - 1))
            gl = math.cos((pan + 1.0) * math.pi * 0.25)
            gr = math.sin((pan + 1.0) * math.pi * 0.25)

            # Slight stereo detune with randomized initial phase so voices never spike together.
            f_l = base_f * detune_ratios[0]
            f_r = base_f * detune_ratios[1]
            w_l = TWO_PI * f_l / SAMPLE_RATE
            w_r = TWO_PI * f_r / SAMPLE_RATE
            p_l = rng.uniform(0.0, TWO_PI)
            p_r = rng.uniform(0.0, TWO_PI)
            # Slow organic vibrato drift (~0.13 Hz, ±0.09%).
            lfo_w = TWO_PI * (0.11 + 0.02 * n_idx) / SAMPLE_RATE
            lfo_p = rng.uniform(0.0, TWO_PI)

            # Keep harmonics cleanly soft on upper notes.
            h2 = 0.30 if base_f < 360.0 else 0.16
            h3 = 0.11 if base_f < 280.0 else 0.05

            for i in range(i0, i1):
                rel = i - i0
                rem = i1 - 1 - i
                env = 1.0
                if rel < fade_in_n:
                    env *= 0.5 * (1.0 - math.cos(math.pi * (rel / fade_in_n)))
                if rem < fade_out_n:
                    env *= 0.5 * (1.0 - math.cos(math.pi * (rem / fade_out_n)))
                if env <= 0.0:
                    continue
                drift = 1.0 + 0.00085 * math.sin(lfo_p)
                sl = math.sin(p_l) + h2 * math.sin(2.0 * p_l) + h3 * math.sin(3.0 * p_l)
                sr = math.sin(p_r) + h2 * math.sin(2.0 * p_r) + h3 * math.sin(3.0 * p_r)
                amp = note_gain * env
                pad_l[i] += sl * amp * gl
                pad_r[i] += sr * amp * gr
                p_l += w_l * drift
                p_r += w_r * (2.0 - drift)
                lfo_p += lfo_w

    # 2. Warm sub-bass with calm breathing contour (half-note pulse @ 96 BPM = 1.25s)
    b_xfade = 0.9
    for start_s, end_s, bass_name, _notes, _arp, _dens, level in chords:
        s0 = max(0.0, start_s - (b_xfade * 0.5 if start_s > 0 else 0.0))
        s1 = min(DURATION_SEC, end_s + (b_xfade * 0.5 if end_s < DURATION_SEC else 0.0))
        i0 = int(round(s0 * SAMPLE_RATE))
        i1 = int(round(s1 * SAMPLE_RATE))
        fi = max(1, int(round((b_xfade if start_s > 0 else 0.35) * SAMPLE_RATE)))
        fo = max(1, int(round((b_xfade if end_s < DURATION_SEC else 0.35) * SAMPLE_RATE)))

        bf = note_hz(bass_name)
        # Keep deep sub comfortable (C2 = 65.4Hz; avoid muddy 43Hz by gentle blend).
        if bf < 64.0:
            sub_f = bf
            upper_f = bf * 2.0
            sub_a, upper_a = 0.72, 0.38
        else:
            sub_f = bf
            upper_f = bf * 2.0
            sub_a, upper_a = 0.88, 0.16
        w_sub = TWO_PI * sub_f / SAMPLE_RATE
        w_up = TWO_PI * upper_f / SAMPLE_RATE
        p_sub = 0.0
        p_up = 0.0

        for i in range(i0, i1):
            t = i / SAMPLE_RATE
            rel = i - i0
            rem = i1 - 1 - i
            env = 1.0
            if rel < fi:
                env *= 0.5 * (1.0 - math.cos(math.pi * (rel / fi)))
            if rem < fo:
                env *= 0.5 * (1.0 - math.cos(math.pi * (rem / fo)))
            # Gentle calm heartbeat breath during middle chapters (11..63s).
            pulse_depth = 0.14 if 11.0 <= t <= 63.0 else 0.05
            breath = (1.0 - pulse_depth) + pulse_depth * (0.5 + 0.5 * math.sin(TWO_PI * (t / 1.25) - math.pi * 0.5))
            s = (sub_a * math.sin(p_sub) + upper_a * math.sin(p_up)) * 0.16 * level * env * breath
            bass_l[i] += s
            bass_r[i] += s
            p_sub += w_sub
            p_up += w_up

    # Low-pass filter evolving gently across the 6 scenes (warm analog movement).
    def pad_cutoff_at(t: float) -> float:
        if t < 11.0:
            return 760.0 + 340.0 * (t / 11.0)
        if t < 22.0:
            return 1100.0 + 480.0 * ((t - 11.0) / 11.0)
        if t < 37.0:
            return 1580.0 + 160.0 * math.sin(math.pi * (t - 22.0) / 15.0)
        if t < 50.0:
            return 1620.0 + 180.0 * math.sin(math.pi * (t - 37.0) / 13.0)
        if t < 63.0:
            return 1520.0 - 200.0 * ((t - 50.0) / 13.0)
        return 1320.0 - 660.0 * ((t - 63.0) / 13.0)

    lp_pl, lp_pr = Biquad(), Biquad()
    hp_pl, hp_pr = Biquad(), Biquad()
    hp_pl.set_highpass(105.0, 0.707)  # keep sub-bass lane uncluttered
    hp_pr.set_highpass(105.0, 0.707)
    lp_bl, lp_br = Biquad(), Biquad()
    lp_bl.set_lowpass(240.0, 0.707)
    lp_br.set_lowpass(240.0, 0.707)

    for i in range(N_SAMPLES):
        if (i & 127) == 0:
            fc = pad_cutoff_at(i / SAMPLE_RATE)
            lp_pl.set_lowpass(fc, 0.68)
            lp_pr.set_lowpass(fc, 0.68)
        # Gentle analog warmth saturation before filtering.
        pl = lp_pl.process(hp_pl.process(soft_clip(pad_l[i], 1.15)))
        pr = lp_pr.process(hp_pr.process(soft_clip(pad_r[i], 1.15)))
        pad_l[i] = pl
        pad_r[i] = pr
        bass_l[i] = lp_bl.process(bass_l[i])
        bass_r[i] = lp_br.process(bass_r[i])

    # 3. Delicate glassy Rhodes / marimba arpeggio pulses (~96 BPM = 0.625s/beat)
    beat_sec = 60.0 / 96.0  # 0.625s exact
    step_sec = beat_sec  # calm quarter-note pulse (sparse double-feel where dense)
    for start_s, end_s, _bass, _notes, arp_notes, density, level in chords:
        t = start_s + 0.3125  # subtle offset off chord attack so pad blooms first
        step_i = 0
        while t < end_s - 0.35:
            # Skip occasional beats on lower density for airy breathing room.
            play = True
            if density < 0.45:
                play = (step_i % 2 == 0)
            elif density < 0.72:
                play = (step_i % 3 != 2)
            # Leave a tiny quiet pocket right around the three chime cues so they sparkle!
            for chime_t in (12.267, 42.200, 72.267):
                if abs(t - chime_t) < 0.42:
                    play = False
                    break
            if play:
                note_name = arp_notes[step_i % len(arp_notes)]
                freq = note_hz(note_name)
                vel = level * (0.145 + 0.042 * rng.random()) * (0.72 if t < 11.0 or t > 68.0 else 1.0)
                pan = -0.38 if (step_i % 2 == 0) else 0.38
                gl = math.cos((pan + 1.0) * math.pi * 0.25)
                gr = math.sin((pan + 1.0) * math.pi * 0.25)
                dur_n = min(2.1, DURATION_SEC - t)
                i0 = int(round(t * SAMPLE_RATE))
                i1 = i0 + int(round(dur_n * SAMPLE_RATE))
                w1 = TWO_PI * freq / SAMPLE_RATE
                w2 = w1 * 2.0
                w3 = w1 * 3.0
                p1 = p2 = p3 = 0.0
                for i in range(i0, i1):
                    dt = (i - i0) / SAMPLE_RATE
                    att = 0.5 * (1.0 - math.cos(math.pi * min(1.0, dt / 0.011)))
                    e1 = math.exp(-dt / 0.62)
                    e2 = math.exp(-dt / 0.21)
                    e3 = math.exp(-dt / 0.075)
                    s = (math.sin(p1) * e1 + 0.24 * math.sin(p2) * e2 + 0.07 * math.sin(p3) * e3) * vel * att
                    arp_l[i] += s * gl
                    arp_r[i] += s * gr
                    p1 += w1
                    p2 += w2
                    p3 += w3
            t += step_sec if density < 0.89 or (step_i % 4 != 1) else beat_sec * 0.5
            step_i += 1

    # Softly roll off highs on the arpeggio so it never fatigues ears or fights ticks.
    lp_al, lp_ar = Biquad(), Biquad()
    lp_al.set_lowpass(4200.0, 0.707)
    lp_ar.set_lowpass(4200.0, 0.707)
    for i in range(N_SAMPLES):
        arp_l[i] = lp_al.process(arp_l[i])
        arp_r[i] = lp_ar.process(arp_r[i])

    # Send pad + arp through shared lush stereo plate reverb; keep sub-bass clean & centered.
    send_l = array.array("d", [0.0]) * N_SAMPLES
    send_r = array.array("d", [0.0]) * N_SAMPLES
    for i in range(N_SAMPLES):
        send_l[i] = pad_l[i] + arp_l[i]
        send_r[i] = pad_r[i] + arp_r[i]

    rev_l, rev_r = apply_stereo_reverb_clean(send_l, send_r, wet=0.34, room_damp=0.40, feedback=0.80)

    mix_l = array.array("d", [0.0]) * N_SAMPLES
    mix_r = array.array("d", [0.0]) * N_SAMPLES

    fade_in_n = int(round(1.5 * SAMPLE_RATE))
    fade_out_n = int(round(3.0 * SAMPLE_RATE))
    fade_out_start = N_SAMPLES - fade_out_n

    # Subtle narrative energy contour: calm hook, warmer body, serene outro.
    for i in range(N_SAMPLES):
        t = i / SAMPLE_RATE
        if t < 11.0:
            arc = 0.80 + 0.14 * (t / 11.0)
        elif t < 50.0:
            arc = 0.94 + 0.10 * math.sin(math.pi * (t - 11.0) / 39.0)
        elif t < 63.0:
            arc = 0.94 - 0.04 * ((t - 50.0) / 13.0)
        else:
            arc = 0.90 - 0.08 * ((t - 63.0) / 13.0)
        ml = (rev_l[i] + bass_l[i]) * arc
        mr = (rev_r[i] + bass_r[i]) * arc
        # 1.5s graceful fade-in
        if i < fade_in_n:
            g = 0.5 * (1.0 - math.cos(math.pi * (i / max(1, fade_in_n - 1))))
            ml *= g
            mr *= g
        # 3.0s graceful fade-out to exact digital zero at frame 2280
        elif i >= fade_out_start:
            k = i - fade_out_start
            g = 0.5 * (1.0 + math.cos(math.pi * (k / max(1, fade_out_n - 1))))
            ml *= g
            mr *= g
        mix_l[i] = ml
        mix_r[i] = mr

    # Soft master bus polish & gain staging so BGM sits ~-14.0 LUFS on disk
    # (when AudioTrack.tsx plays it at volume=0.72 -> ~-16.9 LUFS, combined mix ~-15.6 LUFS!).
    soft_limit_buffer(mix_l, mix_r, threshold=0.60, ceiling=0.78)
    _pk, rms = measure_peak_rms(mix_l, mix_r)
    target_rms = db_to_lin(-14.6)
    if rms > 0:
        gain = target_rms / rms
        scale_buffer(mix_l, mix_r, gain)
    soft_limit_buffer(mix_l, mix_r, threshold=0.66, ceiling=0.80)
    return mix_l, mix_r


def parse_sfx_cues(timeline_path: Path) -> list[tuple[int, str, float]]:
    """Read exact SFX_CUES array directly from src/config/timeline.ts."""
    text = timeline_path.read_text(encoding="utf-8")
    m = re.search(r"export const SFX_CUES[^=]*=\s*\[(.*?)\]\s*as const;", text, re.DOTALL)
    if not m:
        raise RuntimeError(f"Could not locate SFX_CUES in {timeline_path}")
    block = m.group(1)
    cues: list[tuple[int, str, float]] = []
    for cm in re.finditer(
        r"frame:\s*(\d+)\s*,\s*type:\s*'(whoosh|click|pop|chime|tick)'\s*,\s*volume:\s*([0-9.]+)",
        block,
    ):
        cues.append((int(cm.group(1)), cm.group(2), float(cm.group(3))))
    return cues


def bgm_duck_gain_at_frame(frame: float, cues: Sequence[tuple[int, str, float]]) -> float:
    """Mirror AudioTrack.tsx calm ducking envelope for exact mix-check parity."""
    duck_db = 0.0
    for cue_frame, cue_type, _vol in cues:
        if cue_type == "chime":
            depth, attack, hold, release = -2.6, 4.0, 16.0, 26.0
        elif cue_type == "whoosh":
            depth, attack, hold, release = -1.8, 3.0, 6.0, 14.0
        else:
            continue
        df = frame - cue_frame
        if -attack <= df <= hold + release:
            if df < 0:
                w = (df + attack) / attack
            elif df <= hold:
                w = 1.0
            else:
                w = 1.0 - (df - hold) / release
            w = 0.5 - 0.5 * math.cos(math.pi * clamp(w, 0.0, 1.0))
            duck_db = min(duck_db, depth * w)
    return BGM_TRACK_VOLUME * db_to_lin(duck_db)


def render_mix_check(
    bgm: tuple[array.array, array.array],
    sfx_map: dict[str, tuple[array.array, array.array]],
    cues: Sequence[tuple[int, str, float]],
    out_path: Path,
) -> tuple[float, float]:
    bgm_l, bgm_r = bgm
    mix_l = array.array("d", [0.0]) * N_SAMPLES
    mix_r = array.array("d", [0.0]) * N_SAMPLES

    # Apply AudioTrack.tsx volume + ducking curve per frame (interpolated smoothly).
    gain_prev = bgm_duck_gain_at_frame(0.0, cues)
    for f in range(TOTAL_FRAMES):
        i0 = f * (SAMPLE_RATE // FPS)
        i1 = (f + 1) * (SAMPLE_RATE // FPS)
        gain_next = bgm_duck_gain_at_frame(float(f + 1), cues)
        dg = (gain_next - gain_prev) / max(1, i1 - i0)
        g = gain_prev
        for i in range(i0, i1):
            mix_l[i] = bgm_l[i] * g
            mix_r[i] = bgm_r[i] * g
            g += dg
        gain_prev = gain_next

    for frame, cue_type, vol in cues:
        sl, sr = sfx_map[cue_type]
        i0 = int(round((frame / FPS) * SAMPLE_RATE))
        length = min(len(sl), N_SAMPLES - i0)
        for k in range(length):
            mix_l[i0 + k] += sl[k] * vol
            mix_r[i0 + k] += sr[k] * vol

    peak, rms = measure_peak_rms(mix_l, mix_r)
    write_wav_stereo_16(out_path, mix_l, mix_r, dither_seed=999)
    return peak, rms


def report_stem(name: str, path: Path, stereo: tuple[array.array, array.array]) -> None:
    pk, rms = measure_peak_rms(stereo[0], stereo[1])
    dur = len(stereo[0]) / SAMPLE_RATE
    size_kb = path.stat().st_size / 1024.0
    print(
        f"  {name:<16} {dur:5.2f}s  {size_kb:8.1f} KB  "
        f"peak {lin_to_db(pk):+6.2f} dBFS  rms {lin_to_db(rms):+6.2f} dBFS"
    )


def main() -> None:
    t0 = time.perf_counter()
    print(f"Synthesizing Unswap explainer audio stems @ {SAMPLE_RATE} Hz stereo...")

    OUT_DIR.mkdir(parents=True, exist_ok=True)

    sfx_whoosh = synth_whoosh()
    sfx_click = synth_click()
    sfx_pop = synth_pop()
    sfx_chime = synth_chime()
    sfx_tick = synth_tick()
    bgm_bed = synth_bgm_bed()

    stems: list[tuple[str, str, tuple[array.array, array.array], int]] = [
        ("bgm-bed.wav", "bgm", bgm_bed, 11),
        ("sfx-whoosh.wav", "whoosh", sfx_whoosh, 22),
        ("sfx-click.wav", "click", sfx_click, 33),
        ("sfx-pop.wav", "pop", sfx_pop, 44),
        ("sfx-chime.wav", "chime", sfx_chime, 55),
        ("sfx-tick.wav", "tick", sfx_tick, 66),
    ]

    for filename, _key, data, seed in stems:
        out_path = OUT_DIR / filename
        write_wav_stereo_16(out_path, data[0], data[1], dither_seed=seed)
        report_stem(filename, out_path, data)

    cues = parse_sfx_cues(TIMELINE_TS)
    sfx_map = {
        "whoosh": sfx_whoosh,
        "click": sfx_click,
        "pop": sfx_pop,
        "chime": sfx_chime,
        "tick": sfx_tick,
    }
    DEFAULT_MIX_CHECK.parent.mkdir(parents=True, exist_ok=True)
    mix_pk, mix_rms = render_mix_check(bgm_bed, sfx_map, cues, DEFAULT_MIX_CHECK)
    print(f"\nMix preview ({len(cues)} cues from timeline.ts): {DEFAULT_MIX_CHECK}")
    print(
        f"  combined mix     {DURATION_SEC:5.2f}s  "
        f"{DEFAULT_MIX_CHECK.stat().st_size / 1024.0:8.1f} KB  "
        f"peak {lin_to_db(mix_pk):+6.2f} dBFS  rms {lin_to_db(mix_rms):+6.2f} dBFS"
    )
    print(f"Elapsed: {time.perf_counter() - t0:.2f}s")


if __name__ == "__main__":
    main()
