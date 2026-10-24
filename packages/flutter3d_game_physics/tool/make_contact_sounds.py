#!/usr/bin/env python3
"""Synthesises the sounds bodies make meeting: an impact per kind of
material, a scrape per kind of surface slid along, and a roll.

Generated rather than recorded, for the reason `flutter3d_effects`' own
sounds are: no licence to trace and no binary whose origin has to be taken
on trust. An impact is a few decaying modes over a click, the modes of the
material struck: stone high and quickly gone, wood a hollow knock, metal
ringing on. A game turns each one's gain and speed by what the contact does
(`ContactSounds`), so the files are the timbre and the physics is the
performance.

Mono WAV at 22 050 Hz, into `assets/`, which the package declares. Seeded,
so running it again writes the same bytes.

Usage:  python3 tool/make_contact_sounds.py
"""

import math
import pathlib
import random
import struct
import wave

RATE = 22050


def lowpass(samples, cutoff):
    alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
    out, y = [], 0.0
    for s in samples:
        y += alpha * (s - y)
        out.append(y)
    return out


def highpass(samples, cutoff):
    low = lowpass(samples, cutoff)
    return [s - l for s, l in zip(samples, low)]


def loop_blend(samples, blend):
    """The tail laid over the head, so the loop has no click where it wraps."""
    n = len(samples) - blend
    out = samples[:n]
    for i in range(blend):
        t = i / blend
        out[i] = out[i] * t + samples[n + i] * (1.0 - t)
    return out


def write(path, samples, gain):
    peak = max(1e-9, max(abs(s) for s in samples))
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(
            b"".join(
                struct.pack("<h", int(max(-1.0, min(1.0, s / peak * gain)) * 32767))
                for s in samples
            )
        )


def impact(rng, seconds, modes, click, click_cutoff, click_decay):
    """Decaying sine modes, each (frequency Hz, amplitude, decay s), over a
    burst of filtered noise as the surfaces strike."""
    n = int(seconds * RATE)
    noise = lowpass([rng.uniform(-1, 1) for _ in range(n)], click_cutoff)
    out = []
    phases = [rng.uniform(0, 2 * math.pi) for _ in modes]
    for i in range(n):
        s = i / RATE
        ring = sum(
            a * math.exp(-s / d) * math.sin(2 * math.pi * f * s + p)
            for (f, a, d), p in zip(modes, phases)
        )
        out.append(ring + click * noise[i] * math.exp(-s / click_decay))
    # A fade over the last few milliseconds, so the file ends on silence.
    fade = int(0.01 * RATE)
    for k in range(fade):
        out[n - fade + k] *= 1.0 - k / fade
    return out


def scrape(rng, seconds, low, high, grain, grit):
    """Band-limited noise with grains in it: what one surface dragged over
    another sounds like, as a loop."""
    n = int(seconds * RATE)
    white = [rng.uniform(-1, 1) for _ in range(n)]
    band = highpass(lowpass(white, high), low)
    bumps = [0.0] * n
    t = 0
    while t < n:
        t += int(rng.expovariate(grain) * RATE) + 1
        size = rng.uniform(0.3, 1.0)
        length = int(0.004 * RATE)
        for k in range(min(length, n - t)):
            bumps[t + k] += size * rng.uniform(-1, 1) * math.exp(-4.0 * k / length)
    bumps = highpass(bumps, low)
    return loop_blend([b + grit * u for b, u in zip(band, bumps)], int(0.2 * RATE))


def main():
    out = pathlib.Path(__file__).resolve().parent.parent / "assets"
    out.mkdir(exist_ok=True)
    rng = random.Random(11)

    # Stone: stiff and dense, so its modes are high and die fast; most of
    # what is heard is the click.
    write(
        out / "impact_stone.wav",
        impact(
            rng,
            0.35,
            [(1870, 0.5, 0.018), (3120, 0.35, 0.012), (4410, 0.25, 0.008)],
            click=1.6,
            click_cutoff=6000,
            click_decay=0.006,
        ),
        gain=0.9,
    )

    # Wood: a hollow knock, low modes that last a little.
    write(
        out / "impact_wood.wav",
        impact(
            rng,
            0.4,
            [(410, 1.0, 0.045), (930, 0.5, 0.03), (1570, 0.25, 0.018)],
            click=0.6,
            click_cutoff=2500,
            click_decay=0.008,
        ),
        gain=0.9,
    )

    # Metal: inharmonic modes, ringing on long after the hit.
    write(
        out / "impact_metal.wav",
        impact(
            rng,
            1.2,
            [(620, 0.7, 0.35), (1710, 0.6, 0.25), (2950, 0.4, 0.18), (4630, 0.2, 0.1)],
            click=0.5,
            click_cutoff=7000,
            click_decay=0.004,
        ),
        gain=0.8,
    )

    # A soft thing, or one the table does not know: a dull thud.
    write(
        out / "impact_soft.wav",
        impact(
            rng,
            0.3,
            [(140, 1.0, 0.03), (260, 0.4, 0.02)],
            click=0.8,
            click_cutoff=700,
            click_decay=0.015,
        ),
        gain=0.9,
    )

    # Scrapes: stone gritty and bright, wood a softer rasp.
    write(
        out / "scrape_stone_loop.wav",
        scrape(rng, 2.0, low=900, high=7000, grain=180.0, grit=0.7),
        gain=0.6,
    )
    write(
        out / "scrape_wood_loop.wav",
        scrape(rng, 2.0, low=250, high=2600, grain=90.0, grit=0.5),
        gain=0.6,
    )

    # A roll: a low rumble with a slow wobble, as a ball's turning shows.
    n = int(2.0 * RATE)
    rumble = lowpass([rng.uniform(-1, 1) for _ in range(n)], 320)
    roll = [
        r * (0.8 + 0.2 * math.sin(2 * math.pi * 3.0 * i / RATE))
        for i, r in enumerate(rumble)
    ]
    write(out / "roll_loop.wav", loop_blend(roll, int(0.2 * RATE)), gain=0.6)


if __name__ == "__main__":
    main()
