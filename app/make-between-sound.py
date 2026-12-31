#!/usr/bin/env python3
"""Makes res/raw/between.wav, what's heard between two posts: a pause, three falling notes, a
longer pause. It plays at the listener's speed, so at 1.5x its 8 seconds take a little over 5."""
import math
import struct
import wave
from pathlib import Path

RATE, LENGTH = 22_050, 8.0
NOTES = [(1.8, 659.26), (2.5, 523.25), (3.2, 392.00)]  # E5, C5, G4: seconds in, and pitch


def level(t):
    total = 0.0
    for start, pitch in NOTES:
        s = t - start
        if s >= 0:
            fade = min(s / 0.015, 1) * math.exp(-s * 2.6)
            total += fade * sum(a * math.sin(2 * math.pi * pitch * k * s) for k, a in ((1, 1), (2, 0.25), (3, 0.08)))
    return total * min((LENGTH - t) / 0.5, 1)


samples = [level(i / RATE) for i in range(int(RATE * LENGTH))]
scale = 9000 / max(map(abs, samples))
with wave.open(str(Path(__file__).parent / "src/main/res/raw/between.wav"), "wb") as out:
    out.setparams((1, 2, RATE, 0, "NONE", ""))
    out.writeframes(b"".join(struct.pack("<h", round(s * scale)) for s in samples))
