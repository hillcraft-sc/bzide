"""Renders a made-up track as a WAV, with numpy only. Our own music, so
screenshots carry no one else's audio.

    python synth.py <genre> <seconds> <seed> <output.wav>

Synthwave is here; the other genres are in genres.py, which reuses these sounds.
"""
import sys
import wave

import numpy as np

RATE = 44100


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def env(n, attack=0.005, release=0.1):
    t = np.arange(n) / RATE
    a = np.minimum(t / attack, 1.0)
    r = np.minimum((n / RATE - t) / release, 1.0)
    return a * np.clip(r, 0, 1)


def saw(freq, n, detune=0.0):
    t = np.arange(n) / RATE
    out = np.zeros(n)
    for d in (-detune, 0.0, detune):  # a little detune sounds wider
        out += 2 * ((t * freq * (1 + d)) % 1.0) - 1
    return out / 3


def lowpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / RATE)
    y = np.zeros_like(x)
    prev = 0.0
    for i, v in enumerate(x):  # one-pole filter; slow but the tracks are short
        prev = (1 - a) * v + a * prev
        y[i] = prev
    return y


def add(mix, start, sound, gain):
    end = min(len(mix), start + len(sound))
    if end > start:
        mix[start:end] += sound[: end - start] * gain


def kick(n=9000):
    t = np.arange(n) / RATE
    return np.sin(2 * np.pi * (45 * t + 90 * (1 - np.exp(-t * 30)) / 30)) * np.exp(-t * 18)


def snare(rng, n=11000):
    t = np.arange(n) / RATE
    return (rng.uniform(-1, 1, n) * 0.8 + np.sin(2 * np.pi * 190 * t) * 0.4) * np.exp(-t * 20)


def hat(rng, n=2500, decay=90):
    t = np.arange(n) / RATE
    noise = rng.uniform(-1, 1, n)
    return (noise - np.concatenate([[0], noise[:-1]])) * np.exp(-t * decay)


def synthwave(seconds, seed):
    rng = np.random.default_rng(seed)
    bpm = 100
    beat = int(RATE * 60 / bpm)
    bars = int(seconds * bpm / 240) + 1
    mix = np.zeros(bars * 4 * beat + RATE * 3)
    # Am - F - C - G, one chord per bar; roots as MIDI notes.
    chords = [(57, (57, 60, 64)), (53, (53, 57, 60)), (48, (52, 55, 60)), (55, (55, 59, 62))]
    scale = [57, 60, 62, 64, 67, 69, 72]  # A minor pentatonic-ish, for the lead
    for bar in range(bars):
        root, notes = chords[bar % 4]
        base = bar * 4 * beat
        # Pad: sustained detuned saws, softened.
        for m in notes:
            pad = lowpass(saw(hz(m), 4 * beat, 0.004), 1400) * env(4 * beat, 0.3, 0.4)
            add(mix, base, pad, 0.11)
        for step in range(16):  # sixteenth-note arpeggio bass
            n = beat // 4
            freq = hz(root - 12 + (12 if step % 4 == 2 else 0))
            add(mix, base + step * n, lowpass(saw(freq, n, 0.002), 900) * env(n, 0.003, 0.03), 0.30)
        for b in range(4):
            add(mix, base + b * beat, kick(), 0.9)
            if b in (1, 3):
                add(mix, base + b * beat, snare(rng), 0.45)
        for step in range(8):
            add(mix, base + step * beat // 2, hat(rng), 0.22 if step % 2 else 0.14)
        if bar >= 4 and bar % 8 < 6:  # the lead comes in after four bars
            for q in range(4):
                if rng.random() < 0.85:
                    m = scale[int(rng.integers(0, len(scale)))]
                    n = beat * int(rng.choice([1, 1, 2]))
                    lead = lowpass(saw(hz(m + 12), n, 0.006), 3200) * env(n, 0.01, 0.2)
                    add(mix, base + q * beat, lead, 0.16)
    mix = mix[: int(seconds * RATE)]
    mix[-RATE * 2:] *= np.linspace(1, 0, RATE * 2)  # fade out
    return mix / max(1e-9, np.abs(mix).max()) * 0.85


GENRES = {"Synthwave": synthwave}


def write_wav(path, mono):
    stereo = np.stack([mono, np.roll(mono, 120)], axis=1)  # a hair of width
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((stereo * 32767).astype(np.int16).tobytes())


if __name__ == "__main__":
    from genres import GENRES as OTHERS  # imported late: genres.py imports this file
    GENRES.update(OTHERS)
    genre, seconds, seed, out = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    write_wav(out, GENRES[genre](seconds, seed))
    print(out)
