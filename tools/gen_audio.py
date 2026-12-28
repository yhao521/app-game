#!/usr/bin/env python3
"""程序化生成占位音频素材（BGM 循环 + 音效），输出到 assets/audio/。

用法：python3 tools/gen_audio.py
不依赖任何第三方库，所有音频由数学合成得到，可商用、无版权问题。
"""
import math
import os
import random
import struct
import wave

SR = 22050
BASE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "audio")
TAU = math.pi * 2.0

NOTE_INDEX = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6,
              "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}


def freq(midi):
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def n(name):
    """把 'C4' / 'A#3' 转成 MIDI 编号。"""
    if name[1] in ("#", "b"):
        pitch = name[:2]
        octave = int(name[2:])
    else:
        pitch = name[:1]
        octave = int(name[1:])
    return 12 * (octave + 1) + NOTE_INDEX[pitch]


def write_wav(rel_path, samples):
    path = os.path.join(BASE, rel_path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.86 / peak if peak > 0.86 else 1.0
    with wave.open(path, "w") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for s in samples:
            v = int(max(-1.0, min(1.0, s * scale)) * 32767)
            frames += struct.pack("<h", v)
        w.writeframes(bytes(frames))


class Track:
    """可叠加写入音符的简易音轨。"""

    def __init__(self, duration):
        self.n = int(duration * SR)
        self.buf = [0.0] * self.n

    def add_tone(self, start, dur, midi, amp=0.3, wave_type="sine", attack=0.01, release=0.05,
                 decay=0.0, vibrato=0.0, vib_rate=5.5, pan=0.0):
        s0 = int(start * SR)
        length = int(dur * SR)
        f = freq(midi)
        ph = 0.0
        for i in range(length):
            t = i / SR
            if t < attack:
                env = t / attack
            elif t > dur - release:
                env = max(0.0, (dur - t) / release)
            else:
                env = 1.0
            if decay > 0.0:
                env *= math.exp(-decay * t)
            ff = f
            if vibrato > 0.0:
                ff = f * (1.0 + vibrato * math.sin(TAU * vib_rate * t))
            ph += TAU * ff / SR
            if wave_type == "sine":
                v = math.sin(ph)
            elif wave_type == "tri":
                v = (2.0 / math.pi) * math.asin(math.sin(ph))
            elif wave_type == "soft":
                v = 0.72 * math.sin(ph) + 0.22 * math.sin(2 * ph) + 0.06 * math.sin(3 * ph)
            elif wave_type == "bell":
                v = math.sin(ph) + 0.35 * math.sin(2.01 * ph) + 0.18 * math.sin(3.02 * ph)
            else:  # square-soft
                v = math.tanh(2.4 * math.sin(ph))
            idx = s0 + i
            if 0 <= idx < self.n:
                self.buf[idx] += v * env * amp * (1.0 - pan * 0.5)

    def add_noise(self, start, dur, amp=0.2, decay=18.0, color=0.0, lowpass=0.0, rng=None):
        rng = rng or random
        s0 = int(start * SR)
        length = int(dur * SR)
        lp = 0.0
        for i in range(length):
            t = i / SR
            env = math.exp(-decay * t)
            white = rng.uniform(-1.0, 1.0)
            if lowpass > 0.0:
                lp += (white - lp) * lowpass
                white = lp
            if color > 0.0:
                white = white * (1.0 - color) + color * math.sin(TAU * 90.0 * t) * env
            idx = s0 + i
            if 0 <= idx < self.n:
                self.buf[idx] += white * env * amp
        # 结尾补一小段静音避免爆音
        for i in range(length, min(self.n, s0 + length + 120)):
            self.buf[i] *= 0.0

    def add_kick(self, start, amp=0.5):
        s0 = int(start * SR)
        dur = 0.16
        for i in range(int(dur * SR)):
            t = i / SR
            f = 120.0 * math.exp(-t * 26.0) + 42.0
            env = math.exp(-t * 18.0)
            idx = s0 + i
            if 0 <= idx < self.n:
                self.buf[idx] += math.sin(TAU * f * t) * env * amp

    def add_snare(self, start, amp=0.25, rng=None):
        rng = rng or random
        s0 = int(start * SR)
        dur = 0.14
        for i in range(int(dur * SR)):
            t = i / SR
            env = math.exp(-t * 30.0)
            v = rng.uniform(-1.0, 1.0) * 0.7 + math.sin(TAU * 190.0 * t) * 0.4
            idx = s0 + i
            if 0 <= idx < self.n:
                self.buf[idx] += v * env * amp

    def add_hat(self, start, amp=0.12, rng=None, dur=0.04):
        rng = rng or random
        s0 = int(start * SR)
        for i in range(int(dur * SR)):
            t = i / SR
            env = math.exp(-t * 80.0)
            idx = s0 + i
            if 0 <= idx < self.n:
                self.buf[idx] += rng.uniform(-1.0, 1.0) * env * amp

    def finish(self, fade=0.05):
        # 首尾淡入淡出，保证循环/播放无爆音
        k = int(fade * SR)
        for i in range(min(k, self.n)):
            self.buf[i] *= i / k
            self.buf[self.n - 1 - i] *= i / k
        return self.buf


def compose(name, bpm, duration, melody, chords, bass_pattern, drums, wave_type="soft",
            seed=1, melody_amp=0.3, chord_amp=0.14, bass_amp=0.3, lead_bell=0.0):
    """按小节生成 BGM。melody 是 (start_beat, dur_beats, note) 列表（循环铺满总时长）。"""
    rng = random.Random(seed)
    tr = Track(duration)
    beat = 60.0 / bpm
    total_beats = duration / beat

    # 和弦铺底：每个和弦按 beat 数持续
    chord_len, chord_notes = chords
    t_beat = 0.0
    ci = 0
    while t_beat < total_beats:
        for note in chord_notes:
            tr.add_tone(t_beat * beat, chord_len * beat * 0.96, n(note), chord_amp,
                        "sine", attack=0.25, release=0.5, vibrato=0.002)
        t_beat += chord_len
        ci += 1

    # 贝斯
    for b in range(int(total_beats * 2)):
        t = b * beat * 0.5
        if t >= duration:
            break
        pat = bass_pattern[b % len(bass_pattern)]
        if pat is not None:
            root = chords[1][0]
            tr.add_tone(t, beat * 0.42, n(root) - 12, bass_amp, "tri", attack=0.008, release=0.06, decay=2.5)

    # 旋律
    mlen = melody[-1][0] + melody[-1][1]
    rep = 0
    while rep * mlen * beat < total_beats:
        for st, d, note in melody:
            t = (rep * mlen + st) * beat
            if t >= duration - 0.05:
                continue
            dsec = min(d * beat, duration - t)
            tr.add_tone(t, dsec * 0.94, n(note), melody_amp, wave_type, attack=0.012,
                        release=min(0.12, dsec * 0.4), decay=0.9, vibrato=0.004)
            if lead_bell > 0.0:
                tr.add_tone(t, dsec * 0.5, n(note) + 12, lead_bell, "bell", attack=0.004, release=0.1, decay=4.0)
        rep += 1

    # 鼓组
    if drums:
        for b in range(int(total_beats)):
            t = b * beat
            if b % 2 == 0:
                tr.add_kick(t, 0.42)
            else:
                tr.add_snare(t, 0.2, rng)
            tr.add_hat(t + beat * 0.5, 0.08, rng)
            tr.add_hat(t + beat * 0.25, 0.04, rng, 0.03)
            tr.add_hat(t + beat * 0.75, 0.05, rng, 0.03)

    write_wav(os.path.join("bgm", name + ".wav"), tr.finish(0.12))
    print("bgm", name, "%.1fs" % duration)


def build_bgm():
    # 主菜单：温暖明亮的 C 大调五声音阶
    compose("menu", 92, 19.2,
            melody=[(0, 1, "E5"), (1, 0.5, "G5"), (1.5, 0.5, "A5"), (2, 1, "G5"), (3, 1, "E5"),
                    (4, 1, "D5"), (5, 0.5, "E5"), (5.5, 0.5, "G5"), (6, 1.5, "E5"), (7.5, 0.5, "D5"),
                    (8, 1, "C5"), (9, 0.5, "D5"), (9.5, 0.5, "E5"), (10, 1, "G5"), (11, 1, "A5"),
                    (12, 1, "G5"), (13, 0.5, "E5"), (13.5, 0.5, "D5"), (14, 2, "C5")],
            chords=(4, ["C3", "E3", "G3", "C4"]),
            bass_pattern=[0, None, 0, None, 0, None, 0, None],
            drums=False, wave_type="soft", seed=11, melody_amp=0.3, chord_amp=0.16, bass_amp=0.24,
            lead_bell=0.05)

    # 地图：轻快的 G 大调五声音阶，加入铃声点缀
    compose("map", 108, 17.8,
            melody=[(0, 0.5, "D5"), (0.5, 0.5, "E5"), (1, 1, "G5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 1, "E5"),
                    (4, 0.5, "D5"), (4.5, 0.5, "E5"), (5, 0.5, "G5"), (5.5, 0.5, "A5"), (6, 1, "B5"), (7, 1, "A5"),
                    (8, 0.5, "G5"), (8.5, 0.5, "A5"), (9, 1, "B5"), (10, 0.5, "A5"), (10.5, 0.5, "G5"), (11, 1, "E5"),
                    (12, 1, "D5"), (13, 0.5, "E5"), (13.5, 0.5, "D5"), (14, 2, "G5")],
            chords=(4, ["G3", "B3", "D4", "G4"]),
            bass_pattern=[0, 0, None, 0, 0, 0, None, 0],
            drums=True, wave_type="tri", seed=22, melody_amp=0.27, chord_amp=0.13, bass_amp=0.28,
            lead_bell=0.04)

    # 战斗：A 小调五声音阶，节奏紧凑
    compose("battle", 132, 14.5,
            melody=[(0, 0.5, "A4"), (0.5, 0.5, "C5"), (1, 0.5, "D5"), (1.5, 0.5, "E5"), (2, 1, "G5"), (3, 0.5, "E5"), (3.5, 0.5, "D5"),
                    (4, 0.5, "C5"), (4.5, 0.5, "A4"), (5, 1, "C5"), (6, 0.5, "D5"), (6.5, 0.5, "E5"), (7, 1, "D5"),
                    (8, 0.5, "E5"), (8.5, 0.5, "G5"), (9, 0.5, "A5"), (9.5, 0.5, "G5"), (10, 1, "E5"), (11, 1, "D5"),
                    (12, 0.5, "C5"), (12.5, 0.5, "D5"), (13, 0.5, "E5"), (13.5, 0.5, "D5"), (14, 1, "C5"), (15, 0.5, "A4"), (15.5, 0.5, "C5")],
            chords=(4, ["A2", "C3", "E3", "A3"]),
            bass_pattern=[0, 0, 0, 0, 0, 0, 0, 0],
            drums=True, wave_type="soft", seed=33, melody_amp=0.3, chord_amp=0.12, bass_amp=0.3,
            lead_bell=0.06)

    # 商店：悠闲的 F 大调
    compose("shop", 100, 14.4,
            melody=[(0, 1, "A5"), (1, 0.5, "G5"), (1.5, 0.5, "F5"), (2, 1, "G5"), (3, 1, "A5"),
                    (4, 0.5, "C6"), (4.5, 0.5, "A5"), (5, 1, "G5"), (6, 1.5, "F5"), (7.5, 0.5, "D5"),
                    (8, 1, "F5"), (9, 0.5, "G5"), (9.5, 0.5, "A5"), (10, 1, "C6"), (11, 1, "A5"),
                    (12, 1, "G5"), (13, 0.5, "A5"), (13.5, 0.5, "G5"), (14, 2, "F5")],
            chords=(4, ["F3", "A3", "C4", "F4"]),
            bass_pattern=[0, None, 0, None, 0, None, 0, None],
            drums=False, wave_type="bell", seed=44, melody_amp=0.22, chord_amp=0.15, bass_amp=0.24)


def sfx(name, build):
    tr = build()
    write_wav(os.path.join("sfx", name + ".wav"), tr.finish(0.01))


def build_sfx():
    rng = random.Random(7)

    def click():
        tr = Track(0.09)
        tr.add_tone(0.0, 0.07, n("A5"), 0.5, "sine", attack=0.002, release=0.04, decay=20)
        tr.add_tone(0.0, 0.05, n("E6"), 0.2, "bell", attack=0.002, release=0.03, decay=30)
        return tr

    def play():
        tr = Track(0.24)
        tr.add_tone(0.0, 0.1, n("C5"), 0.45, "soft", attack=0.003, release=0.05, decay=8)
        tr.add_tone(0.07, 0.15, n("G5"), 0.5, "soft", attack=0.003, release=0.08, decay=8)
        return tr

    def hit():
        tr = Track(0.22)
        tr.add_noise(0.0, 0.14, 0.55, decay=36, rng=rng)
        tr.add_tone(0.0, 0.12, n("E2"), 0.6, "sine", attack=0.002, release=0.08, decay=22)
        return tr

    def awaken():
        tr = Track(1.2)
        for i, note in enumerate(["A4", "C5", "D5", "E5", "G5", "A5", "C6"]):
            t = i * 0.07
            tr.add_tone(t, 0.5, n(note), 0.32, "bell", attack=0.004, release=0.3, decay=3.5)
            tr.add_tone(t, 0.4, n(note) - 12, 0.22, "soft", attack=0.01, release=0.25, decay=4.5)
        tr.add_noise(0.45, 0.6, 0.12, decay=6, lowpass=0.5, rng=rng)
        tr.add_tone(0.5, 0.6, n("A3"), 0.28, "tri", attack=0.05, release=0.3, decay=2)
        return tr

    def ready():
        tr = Track(0.6)
        tr.add_tone(0.0, 0.25, n("E5"), 0.4, "bell", attack=0.003, release=0.12, decay=7)
        tr.add_tone(0.14, 0.4, n("B5"), 0.45, "bell", attack=0.003, release=0.2, decay=6)
        tr.add_tone(0.28, 0.3, n("E6"), 0.35, "bell", attack=0.003, release=0.2, decay=6)
        return tr

    def win():
        tr = Track(1.6)
        seq = [("C5", 0.0, 0.16), ("E5", 0.16, 0.16), ("G5", 0.32, 0.16), ("C6", 0.48, 0.55)]
        for note, t, d in seq:
            tr.add_tone(t, d + 0.2, n(note), 0.4, "soft", attack=0.006, release=0.2, decay=2.4)
            tr.add_tone(t, d + 0.15, n(note) - 12, 0.22, "tri", attack=0.006, release=0.2, decay=2.4)
        for note in ["C4", "E4", "G4"]:
            tr.add_tone(0.48, 1.0, n(note), 0.16, "sine", attack=0.04, release=0.5, decay=1.2, vibrato=0.004)
        return tr

    def lose():
        tr = Track(1.6)
        seq = [("A4", 0.0, 0.28), ("G4", 0.3, 0.28), ("E4", 0.6, 0.28), ("D4", 0.9, 0.6)]
        for note, t, d in seq:
            tr.add_tone(t, d + 0.15, n(note), 0.38, "soft", attack=0.01, release=0.2, decay=2.2, vibrato=0.006)
            tr.add_tone(t, d + 0.1, n(note) - 12, 0.24, "tri", attack=0.01, release=0.2, decay=2.0)
        return tr

    def boss():
        tr = Track(1.2)
        for i in range(4):
            tr.add_tone(i * 0.28, 0.26, n("D2") + (i % 2) * 1, 0.5, "tri", attack=0.01, release=0.1, decay=3.5)
            tr.add_tone(i * 0.28, 0.24, n("A2"), 0.25, "soft", attack=0.01, release=0.1, decay=5)
        tr.add_noise(0.0, 1.0, 0.22, decay=3.5, lowpass=0.08, rng=rng)
        tr.add_noise(0.85, 0.3, 0.35, decay=14, rng=rng)
        return tr

    def coin():
        tr = Track(0.32)
        tr.add_tone(0.0, 0.1, n("E6"), 0.4, "bell", attack=0.002, release=0.08, decay=12)
        tr.add_tone(0.07, 0.22, n("B6"), 0.42, "bell", attack=0.002, release=0.15, decay=10)
        return tr

    def draw():
        tr = Track(0.22)
        tr.add_noise(0.0, 0.2, 0.22, decay=14, lowpass=0.35, rng=rng)
        tr.add_tone(0.02, 0.16, n("D6"), 0.15, "sine", attack=0.02, release=0.1, decay=10)
        return tr

    def heal():
        tr = Track(0.5)
        tr.add_tone(0.0, 0.25, n("G5"), 0.32, "sine", attack=0.02, release=0.12, decay=5)
        tr.add_tone(0.12, 0.32, n("B5"), 0.34, "bell", attack=0.01, release=0.2, decay=6)
        return tr

    def shield():
        tr = Track(0.4)
        tr.add_noise(0.0, 0.25, 0.22, decay=22, rng=rng)
        tr.add_tone(0.0, 0.3, n("B4"), 0.26, "bell", attack=0.002, release=0.2, decay=9)
        tr.add_tone(0.02, 0.26, n("F#5"), 0.2, "bell", attack=0.002, release=0.2, decay=10)
        return tr

    def death():
        tr = Track(0.45)
        for i in range(8):
            t = i * 0.045
            tr.add_tone(t, 0.07, n("E5") - i * 2, 0.3, "tri", attack=0.003, release=0.03, decay=10)
        tr.add_noise(0.0, 0.3, 0.16, decay=16, lowpass=0.2, rng=rng)
        return tr

    for name, fn in [("click", click), ("play", play), ("hit", hit), ("awaken", awaken), ("ready", ready),
                     ("win", win), ("lose", lose), ("boss", boss), ("coin", coin), ("draw", draw),
                     ("heal", heal), ("shield", shield), ("death", death)]:
        sfx(name, fn)
        print("sfx", name)


if __name__ == "__main__":
    build_bgm()
    build_sfx()
    print("done ->", BASE)
