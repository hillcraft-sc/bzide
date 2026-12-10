"""The other seven genre presets for synth.py. Each takes (seconds, seed) and
returns a mono float array. The seed changes key, tempo and note choices, so
tracks on an album differ.
"""
import numpy as np

from synth import RATE, add, env, hat, hz, kick, lowpass, saw, snare

TAU = 2 * np.pi


# --- sounds -----------------------------------------------------------------

def tone(freq, n, decay=3.0, harmonics=((1, 1.0),)):
    t = np.arange(n) / RATE
    out = sum(a * np.sin(TAU * freq * h * t) for h, a in harmonics)
    return out * np.exp(-t * decay) * env(n, 0.002, 0.03)


def epiano(freq, n):
    """A bell-like electric piano, from two sines modulating each other."""
    t = np.arange(n) / RATE
    mod = np.sin(TAU * freq * t) * 1.3 * np.exp(-t * 5)
    return np.sin(TAU * freq * t + mod) * np.exp(-t * 2.4) * env(n, 0.002, 0.05)


def voice(freq, n, vib=0.006, attack=0.03):
    """A held, singing tone with vibrato (a sax, a whistle or a lead guitar)."""
    t = np.arange(n) / RATE
    f = freq * (1 + vib * np.sin(TAU * 5.5 * t) * np.minimum(t / 0.3, 1))
    phase = TAU * np.cumsum(f) / RATE
    return sum(np.sin(k * phase) / k for k in range(1, 6)) * 0.6 * env(n, attack, 0.08)


def pluck(freq, n, rng, damp=0.996):
    """Karplus-Strong: a noise burst that circles a delay line, like a string."""
    p = max(2, int(RATE / freq))
    block = rng.uniform(-1, 1, p)
    block -= block.mean()
    blocks, total = [], 0
    while total < n:
        blocks.append(block)
        total += p
        block = damp * 0.5 * (block + np.roll(block, 1))
    return np.concatenate(blocks)[:n] * env(n, 0.001, 0.05)


def clap(rng):
    n = 9000
    t = np.arange(n) / RATE
    noise = rng.uniform(-1, 1, n)
    out = np.zeros(n)
    for offset in (0, 0.011, 0.022):
        out += np.where(t >= offset, np.exp(-np.clip(t - offset, 0, None) * (60 if offset < 0.022 else 22)), 0)
    return noise * out * 0.6


def bass808(freq, n, decay=3.0):
    t = np.arange(n) / RATE
    phase = TAU * np.cumsum(freq * (1 + 2.2 * np.exp(-t * 45))) / RATE  # a quick pitch drop
    return np.tanh(np.sin(phase) * 1.5) * np.exp(-t * decay) * env(n, 0.002, 0.04)


def boxlp(x, w):
    """A cheap, fast low-pass: a moving average."""
    cs = np.cumsum(np.insert(x, 0, 0.0))
    return np.concatenate([(cs[w:] - cs[:-w]) / w, np.zeros(w - 1)])


def crackle(rng, n, density=30):
    out = rng.uniform(-1, 1, n) * 0.004  # hiss
    for i in rng.integers(0, n, int(n / RATE * density)):
        out[i : i + 3] += rng.uniform(-0.05, 0.05)  # pops
    return out


def echo(mix, seconds, gain):
    d = int(seconds * RATE)
    out = mix.copy()
    out[d:] += mix[:-d] * gain
    out[2 * d:] += mix[:-2 * d] * gain * gain
    return out


class Song:
    def __init__(self, seconds, bpm, seed):
        self.rng = np.random.default_rng(seed)
        self.beat = int(RATE * 60 / bpm)
        self.bars = int(seconds * bpm / 240) + 2
        self.seconds = seconds
        self.mix = np.zeros(self.bars * 4 * self.beat + RATE * 4)

    def at(self, bar, beat):
        return int((bar * 4 + beat) * self.beat)

    def put(self, bar, beat, sound, gain, layer=None):
        add(self.mix if layer is None else layer, self.at(bar, beat), sound, gain)

    def length(self, beats):
        return int(beats * self.beat)

    def finish(self, mix=None):
        mix = (self.mix if mix is None else mix)[: int(self.seconds * RATE)]
        mix[-RATE * 2:] *= np.linspace(1, 0, RATE * 2)
        return mix / max(1e-9, np.abs(mix).max()) * 0.85


def swung(step, swing):
    """Beat position of eighth note `step`; odd ones are pushed late."""
    return step * 0.5 + (swing if step % 2 else 0)


# --- genres -----------------------------------------------------------------

def lofi(seconds, seed):
    s = Song(seconds, 74 + seed % 9, seed)
    shift = int(s.rng.integers(-2, 3))
    prog = [(41, (53, 57, 60, 64)), (40, (52, 55, 59, 62)), (38, (50, 53, 57, 60)), (36, (48, 52, 55, 59))]
    scale = [64, 67, 69, 72, 74, 76]
    for bar in range(s.bars):
        root, notes = prog[bar % 4]
        for beat in (0, 2.5):
            for i, m in enumerate(notes):  # a loose strum
                s.put(bar, beat + i * 0.03, epiano(hz(m + shift), s.length(2)), 0.12)
        s.put(bar, 0, tone(hz(root + shift - 12), s.length(2.2), 2.0), 0.55)
        s.put(bar, 2.5, tone(hz(root + shift - 12), s.length(1.3), 3.0), 0.4)
        s.put(bar, 0, kick(), 0.8)
        s.put(bar, 2.25, kick(), 0.6)
        for b in (1, 3):
            s.put(bar, b, boxlp(snare(s.rng), 6), 0.7)
        for step in range(8):
            s.put(bar, swung(step, 0.2), hat(s.rng), float(s.rng.uniform(0.08, 0.2)))
        if bar % 2 == 1 and bar > 2:
            for q in range(3):
                if s.rng.random() < 0.7:
                    m = scale[int(s.rng.integers(0, len(scale)))] + shift
                    s.put(bar, swung(int(s.rng.integers(0, 7)), 0.2), epiano(hz(m), s.length(1.5)), 0.1)
    mix = s.mix + crackle(s.rng, len(s.mix))
    return s.finish(boxlp(boxlp(mix, 3), 2))  # darker, like a tape


def folk(seconds, seed):
    s = Song(seconds, 90 + seed % 11, seed)
    shift = int(s.rng.integers(-2, 3))
    # Each chord: a bass note and four notes above it, picked in a rolling pattern.
    prog = [(43, (55, 59, 62, 67)), (48, (55, 60, 64, 67)), (50, (57, 62, 66, 69)), (52, (55, 59, 64, 67))]
    pattern = [None, 0, 1, 2, "fifth", 2, 1, 0]
    scale = [67, 69, 71, 74, 76]
    for bar in range(s.bars):
        bass, up = prog[bar % 4]
        for step, p in enumerate(pattern):
            m = bass if p is None else bass + 7 if p == "fifth" else up[p]
            level = 0.5 if p in (None, "fifth") else 0.3
            s.put(bar, step * 0.5, pluck(hz(m + shift), s.length(2.5), s.rng), level)
        s.put(bar, 0, tone(hz(bass + shift - 12), s.length(1.5), 4.0), 0.5)
        s.put(bar, 2, tone(hz(bass + shift - 12), s.length(1.0), 5.0), 0.35)
        for step in range(8):
            if step % 2:
                s.put(bar, step * 0.5, hat(s.rng, 4000, 60), 0.1)
        if bar >= 4 and bar % 2 == 0:  # a whistled tune over the picking
            for step in (0, 3, 5):
                m = scale[int(s.rng.integers(0, len(scale)))] + shift
                s.put(bar, step * 0.5, voice(hz(m), s.length(1.2 if step else 1.6)), 0.12)
    return s.finish(echo(s.mix, 0.31, 0.28))


def jazz(seconds, seed):
    s = Song(seconds, 112 + seed % 13, seed)
    shift = int(s.rng.integers(-2, 3))
    prog = [(38, (53, 57, 60, 62), [62, 65, 69, 72]), (43, (53, 55, 59, 62), [62, 65, 67, 71]),
            (48, (52, 55, 59, 62), [64, 67, 71, 72]), (45, (52, 55, 57, 60), [64, 67, 69, 72])]
    swing = 0.17
    for bar in range(s.bars):
        root, voicing, melody = prog[bar % 4]
        nxt = prog[(bar + 1) % 4][0]
        walk = [root, root + 4 if bar % 2 else root + 3, root + 7, nxt + (1 if bar % 3 else -1)]  # walks to the next root
        for b, m in enumerate(walk):
            s.put(bar, b, tone(hz(m + shift), s.length(0.95), 3.0, ((1, 1.0), (2, 0.4))), 0.7)
        for b in range(4):  # the ride: ding, ding-a, ding, ding-a
            s.put(bar, b, hat(s.rng, 18000, 9), 0.2)
            if b in (1, 3):
                s.put(bar, b + 0.5 + swing, hat(s.rng, 14000, 11), 0.13)
                s.put(bar, b, hat(s.rng, 3000, 80), 0.18)  # the foot hat
        for b in (1, 3):
            s.put(bar, b, boxlp(snare(s.rng), 8), 0.1 * float(s.rng.uniform(0.5, 1.2)))
        for beat in s.rng.choice([0.5, 1.5, 2.5, 3.5], 2, replace=False):  # the piano comping
            for i, m in enumerate(voicing):
                s.put(bar, float(beat) + swing + i * 0.02, epiano(hz(m + shift), s.length(0.8)), 0.1)
        if bar >= 2 and s.rng.random() < 0.8:  # the sax, in short phrases
            beat = 0.0
            for _ in range(int(s.rng.integers(3, 6))):
                if beat >= 3.5:
                    break
                m = int(s.rng.choice(melody + [melody[0] + 2, melody[1] - 1]))
                length = float(s.rng.choice([0.5, 0.5, 1.0]))
                s.put(bar, beat + (swing if beat % 1 else 0), voice(hz(m + 12 + shift), s.length(length * 0.9)), 0.17)
                beat += length + float(s.rng.choice([0, 0, 0.5]))
    return s.finish(echo(s.mix, 0.22, 0.2))


def ambient(seconds, seed):
    s = Song(seconds, 50, seed)
    shift = int(s.rng.integers(-3, 4))
    prog = [(45, (57, 60, 64, 67, 71)), (41, (57, 60, 64, 65, 69)), (48, (55, 59, 60, 64, 67)), (43, (55, 59, 62, 65, 69))]
    scale = [69, 72, 74, 76, 79, 81]
    n = len(s.mix)
    for chord in range(s.bars // 2 + 1):
        root, notes = prog[chord % 4]
        length = s.length(8) + RATE * 4  # long enough to overlap the next chord
        for m in notes:
            f = hz(m + shift)
            t = np.arange(length) / RATE
            pad = sum(np.sin(TAU * f * (1 + d) * t + d * 80) for d in (-0.003, 0, 0.003)) / 3
            pad = pad * (1 + 0.3 * np.sin(TAU * 0.09 * t + m)) * env(length, 3.5, 4.0)
            s.put(chord * 2, 0, pad, 0.09)
        drone = np.sin(TAU * hz(root + shift - 24) * np.arange(length) / RATE) * env(length, 4, 4)
        s.put(chord * 2, 0, drone, 0.28)
    for _ in range(s.bars):  # now and then a soft bell
        if s.rng.random() < 0.6:
            m = scale[int(s.rng.integers(0, len(scale)))] + shift
            s.put(int(s.rng.integers(0, s.bars)), float(s.rng.integers(0, 4)), tone(hz(m), s.length(8), 0.9, ((1, 1.0), (3, 0.15))), 0.12)
    # Wind: hiss that swells and fades slowly.
    swell = np.interp(np.arange(n), np.linspace(0, n, n // (RATE * 6) + 2), s.rng.uniform(0.2, 1.0, n // (RATE * 6) + 2))
    s.mix += boxlp(s.rng.uniform(-1, 1, n), 30) * swell * 0.05
    return s.finish(echo(s.mix, 0.5, 0.4))


def electronic(seconds, seed):
    s = Song(seconds, 120 + seed % 9, seed)
    shift = int(s.rng.integers(-3, 4))
    prog = [45, 41, 36, 43]
    scale = [57, 60, 62, 64, 67, 69, 72]
    drums, melodic = np.zeros_like(s.mix), np.zeros_like(s.mix)
    bass_pattern = [int(s.rng.choice([0, 0, 12, -1])) for _ in range(16)]
    arp_notes = [int(s.rng.integers(0, len(scale))) for _ in range(16)]
    for bar in range(s.bars):
        root = prog[(bar // 2) % 4] + shift
        for b in range(4):
            s.put(bar, b, kick(), 1.0, drums)
            s.put(bar, b + 0.5, hat(s.rng, 9000, 28), 0.3, drums)
            s.put(bar, b + 0.25, hat(s.rng, 2000, 110), 0.1, drums)
        for b in (1, 3):
            s.put(bar, b, clap(s.rng), 0.55, drums)
        for m in (root + 12, root + 15, root + 19):  # the pad
            s.put(bar, 0, boxlp(saw(hz(m), s.length(4), 0.005), 6), 0.07, melodic)
        if bar >= 4:  # the bass comes in
            for step in range(16):
                if bass_pattern[step] >= 0:
                    n = s.length(0.25)
                    note = saw(hz(root - 12 + bass_pattern[step]), n) * env(n, 0.002, 0.03)
                    s.put(bar, step * 0.25, lowpass(note, 500 + 600 * (step % 4 == 0)), 0.35, melodic)
        if bar >= 8:  # and the arpeggio
            for step in range(16):
                if s.rng.random() < 0.65:
                    m = scale[arp_notes[step]] + shift
                    n = s.length(0.4)
                    s.put(bar, step * 0.25, saw(hz(m + 12), n, 0.004) * np.exp(-np.arange(n) / RATE * 14) * env(n, 0.002, 0.02), 0.14, melodic)
    # The sidechain: everything melodic dips on each kick.
    t = (np.arange(len(s.mix)) % s.beat) / RATE
    melodic *= 1 - 0.85 * np.exp(-t / 0.12)
    return s.finish(drums + melodic)


def rock(seconds, seed):
    s = Song(seconds, 118 + seed % 15, seed)
    shift = int(s.rng.integers(-2, 3))
    prog = [40, 45, 38, 47]  # E A D B
    scale = [64, 67, 69, 71, 74]
    for bar in range(s.bars):
        root = prog[bar % 4] + shift
        for step in range(8):
            long_note = step in (0, 4)
            n = s.length(1.8 if long_note else 0.3)
            chord = sum(saw(hz(root + off), n, 0.004) for off in (0, 7, 12))
            guitar = np.tanh(boxlp(chord, 3) * 3.5) * env(n, 0.002, 0.05 if long_note else 0.03)
            s.put(bar, step * 0.5, guitar, 0.2 if long_note else 0.15)
            bass = saw(hz(root - 12), s.length(0.45)) * env(s.length(0.45), 0.003, 0.05)
            s.put(bar, step * 0.5, lowpass(bass, 700), 0.4)
        s.put(bar, 0, kick(), 0.95)
        s.put(bar, 2, kick(), 0.95)
        if s.rng.random() < 0.5:
            s.put(bar, 2.5, kick(), 0.8)
        for b in (1, 3):
            s.put(bar, b, snare(s.rng), 0.75)
        for step in range(8):
            s.put(bar, step * 0.5, hat(s.rng, 4000, 55), 0.17)
        if bar % 4 == 0:
            s.put(bar, 0, hat(s.rng, 60000, 3), 0.3)  # a crash
        if bar >= 4 and bar % 4 in (2, 3):  # lead guitar
            for beat in (0, 1.5, 2.5):
                m = scale[int(s.rng.integers(0, len(scale)))] + 12 + shift
                n = s.length(1.2)
                s.put(bar, beat, np.tanh(voice(hz(m), n, 0.01) * 2.5), 0.16)
    return s.finish()


def hiphop(seconds, seed):
    s = Song(seconds, 86 + seed % 9, seed)
    shift = int(s.rng.integers(-2, 3))
    prog = [(45, (57, 60, 64, 67)), (41, (57, 60, 64, 65)), (38, (53, 57, 60, 62)), (40, (56, 59, 62, 64))]
    scale = [69, 72, 74, 76, 79]
    swing = 0.12
    kicks = [0, 1.75, 2.5]
    for bar in range(s.bars):
        root, notes = prog[bar % 4]
        for beat in kicks:
            s.put(bar, beat, kick(12000), 0.95)
            s.put(bar, beat, bass808(hz(root + shift - 24), s.length(1.2), 3.0), 0.7)
        for b in (1, 3):
            s.put(bar, b, snare(s.rng), 0.6)
            s.put(bar, b, clap(s.rng), 0.35)
        for step in range(8):
            roll = step == 7 and bar % 2 == 1
            s.put(bar, swung(step, swing), hat(s.rng), float(s.rng.uniform(0.1, 0.22)))
            if roll:
                s.put(bar, swung(step, swing) + 0.25, hat(s.rng), 0.16)
        for beat in (0, 2.5):  # chord stabs, short and a bit dusty
            for i, m in enumerate(notes):
                s.put(bar, beat + swing * (beat % 1 > 0) + i * 0.01, epiano(hz(m + shift), s.length(0.7)), 0.11)
        if bar >= 2 and bar % 2 == 1:
            for beat in (0.5, 1.5, 3.0):
                m = scale[int(s.rng.integers(0, len(scale)))] + shift
                s.put(bar, beat, tone(hz(m), s.length(1.2), 3.5, ((1, 1.0), (2, 0.3))), 0.12)
    mix = s.mix + crackle(s.rng, len(s.mix), 18)
    return s.finish(mix)


GENRES = {"Lo-Fi": lofi, "Folk": folk, "Jazz": jazz, "Ambient": ambient,
          "Electronic": electronic, "Rock": rock, "Hip-Hop": hiphop}
