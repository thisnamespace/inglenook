#!/usr/bin/env python3
"""Makes the chimes a check-in can ask with, in Assets/Chimes.

Each is worked out here from sine waves and nothing else: no samples, so nobody else's sound is in them.
Run it from the repository's root after changing one: python3 scripts/make-chimes.py
iOS plays a notification sound only from a file at the top of the app's bundle, in a format it knows. These
are 16-bit mono at 22,050 Hz in a CAF, each under two seconds, quiet and with no hard edge.
"""
import math
import pathlib
import struct

RATE = 22_050
FOLDER = pathlib.Path(__file__).resolve().parent.parent / "Assets" / "Chimes"

# (starts at, pitch in hertz, how loud, how long it takes to die away), all in seconds.
CHIMES = {
    # E, then the C below it: a doorbell heard from another room.
    "chime-two-notes": (1.7, [(0.0, 659.26, 1.0, 0.42), (0.28, 523.25, 0.9, 0.55)], [(1, 1.0), (2, 0.18), (3, 0.05)]),
    # C, E, G, each as the last is fading.
    "chime-rising": (1.8, [(0.0, 523.25, 0.8, 0.35), (0.22, 659.26, 0.85, 0.38), (0.44, 783.99, 0.9, 0.55)], [(1, 1.0), (2, 0.14)]),
    # One low bowl. Its higher parts are not whole multiples, which is what makes a bowl a bowl.
    "chime-bowl": (1.95, [(0.0, 293.66, 1.0, 0.75)], [(1, 1.0), (2.71, 0.28), (5.1, 0.07)]),
}
LOUDEST = 0.5
SOFT_START = 0.012
FADE_OUT = 0.15


def samples(length, notes, parts):
    count = int(length * RATE)
    out = [0.0] * count
    for start, pitch, loud, dies in notes:
        for index in range(int(start * RATE), count):
            t = index / RATE - start
            swell = min(t / SOFT_START, 1.0)
            swell = swell * swell * (3 - 2 * swell)
            for multiple, share in parts:
                # The higher a part, the sooner it goes.
                out[index] += loud * share * swell * math.exp(-t * (0.6 + 0.4 * multiple) / dies) * math.sin(2 * math.pi * pitch * multiple * t)
    for index in range(count):
        left = (count - 1 - index) / RATE
        if left < FADE_OUT:
            out[index] *= left / FADE_OUT
    top = max(abs(value) for value in out)
    return [int(round(value / top * LOUDEST * 32_767)) for value in out]


def caf(values):
    data = struct.pack(f"<{len(values)}h", *values)
    # Linear PCM, whole numbers, little-endian (flag 2): 2 bytes a frame, 1 channel, 16 bits.
    description = struct.pack(">d4sIIIII", RATE, b"lpcm", 2, 2, 1, 1, 16)
    return (struct.pack(">4sHH", b"caff", 1, 0)
            + struct.pack(">4sq", b"desc", len(description)) + description
            + struct.pack(">4sq", b"data", len(data) + 4) + struct.pack(">I", 0) + data)


if __name__ == "__main__":
    FOLDER.mkdir(parents=True, exist_ok=True)
    for name, (length, notes, parts) in CHIMES.items():
        file = FOLDER / f"{name}.caf"
        file.write_bytes(caf(samples(length, notes, parts)))
        print(f"{file.name}: {file.stat().st_size // 1024} KB")
