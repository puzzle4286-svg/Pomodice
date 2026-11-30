"""Generates the alert sounds in assets/sounds/ (mono 16-bit 44.1 kHz WAV).

Run from the project root: python3 tool/generate_sounds.py
"""
import math
import random
import struct
import wave

SR = 44100


def env(i, n, decay, attack=0.004):
    a = min(1.0, i / (attack * SR))
    return a * math.exp(-decay * i / n)


def partials(freqs, dur, decay, amp=0.5):
    n = int(SR * dur)
    out = [0.0] * n
    for f, w, d in freqs:
        for i in range(n):
            out[i] += w * math.sin(2 * math.pi * f * i / SR) * env(i, n, decay * d)
    peak = max(abs(x) for x in out) or 1
    return [amp * x / peak for x in out]


def silence(sec):
    return [0.0] * int(SR * sec)


def chime():
    return partials([(880, 1, 1)], 0.35, 4) + partials([(1318.5, 1, 1)], 0.6, 4, 0.45)


def bell():
    f = 660
    return partials(
        [(f, 1, 1), (f * 2.0, 0.6, 1.4), (f * 2.76, 0.4, 2), (f * 5.4, 0.2, 3), (f * 0.5, 0.3, 0.8)],
        1.6, 3.5)


def fade(i, n, edge):
    """Raised-cosine fade in and out over [edge] samples, so tones never
    start or stop abruptly (an abrupt stop is heard as a click or blip)."""
    if i < edge:
        return 0.5 - 0.5 * math.cos(math.pi * i / edge)
    if i > n - edge:
        return 0.5 - 0.5 * math.cos(math.pi * (n - i) / edge)
    return 1.0


def beep():
    n = int(SR * 0.12)
    edge = int(SR * 0.008)
    tone = [0.4 * math.sin(2 * math.pi * 1000 * i / SR) * fade(i, n, edge) for i in range(n)]
    return tone + silence(0.08) + tone + silence(0.08) + tone


def gong():
    f = 98
    n = int(SR * 2.6)
    out = []
    for i in range(n):
        t = i / SR
        vib = 1 + 0.003 * math.sin(2 * math.pi * 5 * t)
        x = (math.sin(2 * math.pi * f * vib * t)
             + 0.6 * math.sin(2 * math.pi * f * 2.03 * t) * math.exp(-1.5 * t)
             + 0.4 * math.sin(2 * math.pi * f * 3.1 * t) * math.exp(-2.5 * t)
             + 0.2 * math.sin(2 * math.pi * f * 4.7 * t) * math.exp(-4 * t))
        out.append(x * env(i, n, 2.2, attack=0.02))
    peak = max(abs(x) for x in out)
    return [0.55 * x / peak for x in out]


def knock():
    rnd = random.Random(7)
    def one():
        n = int(SR * 0.09)
        return [0.6 * (math.sin(2 * math.pi * 820 * i / SR) + 0.3 * (rnd.random() * 2 - 1) * math.exp(-60 * i / SR))
                * math.exp(-45 * i / SR) for i in range(n)]
    return one() + silence(0.12) + one()


def finish(samples):
    """Fade the last 40 ms to exact silence and add a short silent tail, so
    playback never ends mid-wave."""
    n = len(samples)
    edge = min(n, int(SR * 0.04))
    out = list(samples)
    for k in range(edge):
        i = n - edge + k
        out[i] *= 0.5 + 0.5 * math.cos(math.pi * k / edge)
    return out + silence(0.08)


def write(name, samples):
    samples = finish(samples)
    with wave.open(f'assets/sounds/{name}.wav', 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, x)) * 32767)) for x in samples))


for name, fn in [('chime', chime), ('bell', bell), ('beep', beep), ('gong', gong), ('knock', knock)]:
    write(name, fn())
