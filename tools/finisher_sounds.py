"""Bandes-son des coups finals (version longue et courte), synthétisées : aucune musique ni échantillon externe.

Appelé par generate_sounds.py (python tools/generate_sounds.py). Chaque piste est calée sur le minutage
de shared/FinisherCatalog.luau : l'impact tombe à `impact` secondes, et tout ce qui suit est décalé de
l'arrêt sur image (HIT_STOP) joué par le moteur. Les rythmes de ka et les mélodies sont ORIGINAUX ; à faire
écouter à un musicien antillais avant la sortie.
"""

import numpy as np

RATE = 44100
HIT_STOP = 0.12  # = FinisherTimeline.HIT_STOP_SECONDS

# Minutage (secondes) : (durée, impact) pour la version longue et la courte — copie de FinisherCatalog.
TIMINGS = {
    "kout_tonne": ((4.7, 2.1), (2.5, 0.9)),
    "ti_jean": ((5.5, 2.6), (2.2, 0.6)),
    "tantie_pilon": ((6.2, 2.8), (2.5, 0.5)),
    "la_ka": ((6.0, 3.7), (2.5, 0.8)),
    "pecheur": ((6.5, 3.0), (2.5, 0.8)),
    "tonton_dunk": ((16.5, 12.5), (3.0, 1.2)),
    "capitaine_yole": ((7.0, 3.4), (3.0, 0.8)),
    "soucougnan": ((5.5, 2.8), (2.2, 0.5)),
    "vaval": ((7.0, 3.2), (3.0, 0.6)),
}


class Track:
    """Piste en construction : on pose des sons à des instants donnés (décalés après l'impact)."""

    def __init__(self, seconds, impact, seed):
        self.impact = impact
        self.data = np.zeros(int(RATE * (seconds + HIT_STOP + 0.4)))
        self.rng = np.random.default_rng(seed)

    def at(self, start, sound, gain=1.0):
        if start >= self.impact - 1e-6:
            start += HIT_STOP
        begin = max(0, int(RATE * start))
        end = min(len(self.data), begin + len(sound))
        if end > begin:
            self.data[begin:end] += sound[: end - begin] * gain

    def finish(self):
        signal = self.data
        n = int(RATE * 0.05)
        signal[-n:] *= np.linspace(1, 0, n)
        peak = np.max(np.abs(signal)) or 1.0
        signal = signal / peak * (10 ** (-1.0 / 20))
        return (signal * 32767).astype(np.int16)


# --- Briques -------------------------------------------------------------------------------

def t_axis(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def band_noise(rng, seconds, low, high):
    """Bruit filtré dans une bande de fréquences (par transformée de Fourier : rapide)."""
    n = max(1, int(RATE * seconds))
    spectrum = np.fft.rfft(rng.standard_normal(n))
    freqs = np.fft.rfftfreq(n, 1 / RATE)
    spectrum[(freqs < low) | (freqs > high)] = 0
    out = np.fft.irfft(spectrum, n)
    peak = np.max(np.abs(out)) or 1.0
    return out / peak


def env(seconds, attack, release):
    t = t_axis(seconds)
    rise = np.minimum(1, t / max(attack, 1e-4))
    fall = np.minimum(1, (seconds - t) / max(release, 1e-4))
    return rise * np.clip(fall, 0, 1)


def boom(rng, seconds=1.6, strength=1.0):
    """Basse profonde de l'impact."""
    t = t_axis(seconds)
    sweep = 2 * np.pi * np.cumsum(38 + 50 * np.exp(-t / 0.08)) / RATE
    return strength * np.sin(sweep) * np.exp(-t / 0.45)


def crack(rng, seconds=0.35):
    return band_noise(rng, seconds, 900, 7000) * np.exp(-t_axis(seconds) / 0.05)


def cymbal(rng, seconds=1.6):
    return band_noise(rng, seconds, 3500, 14000) * np.exp(-t_axis(seconds) / 0.5) * 0.5


def impact_hit(rng, strength=1.0):
    seconds = 1.8
    out = boom(rng, seconds, strength)
    out[: int(RATE * 0.35)] += crack(rng) * 0.9 * strength
    return out + cymbal(rng, seconds) * 0.8


def drum(rng, freq, strength=1.0, seconds=0.5):
    """Coup de tambour (ka) : peau qui chute en hauteur, attaque de la main."""
    t = t_axis(seconds)
    sweep = 2 * np.pi * np.cumsum(freq * (1 + 0.6 * np.exp(-t / 0.03))) / RATE
    body = np.sin(sweep) * np.exp(-t / (0.18 if freq < 150 else 0.09))
    slap = band_noise(rng, seconds, 800, 5000) * np.exp(-t / 0.012) * 0.6
    return strength * (body + slap)


def wood_click(rng):
    """Ti-bwa : bâton sur du bois."""
    seconds = 0.08
    t = t_axis(seconds)
    return (np.sin(2 * np.pi * 1900 * t) + 0.5 * np.sin(2 * np.pi * 3100 * t)) * np.exp(-t / 0.012)


def flute(freq, seconds, rng):
    t = t_axis(seconds)
    vibrato = 1 + 0.006 * np.sin(2 * np.pi * 5.5 * t)
    phase = 2 * np.pi * np.cumsum(freq * vibrato) / RATE
    tone = np.sin(phase) + 0.18 * np.sin(2 * phase)
    breath = band_noise(rng, seconds, 1500, 6000) * 0.05
    return (tone + breath) * env(seconds, 0.04, 0.08)


def brass(freq, seconds, rng):
    """Cuivre de fanfare : harmoniques, attaque cuivrée."""
    t = t_axis(seconds)
    out = np.zeros_like(t)
    for harmonic in range(1, 8):
        out += np.sin(2 * np.pi * freq * harmonic * t) / harmonic ** 1.3
    brightness = 0.5 + 0.5 * (1 - np.exp(-t / 0.06))
    return out * brightness * env(seconds, 0.03, 0.1) * 0.5


def bell(freq, seconds=1.2, strength=1.0):
    t = t_axis(seconds)
    partials = [(1, 1), (2.76, 0.5), (5.4, 0.25), (8.93, 0.12)]
    out = sum(amp * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t / (0.5 / ratio ** 0.4)) for ratio, amp in partials)
    return strength * out


def whoosh(rng, seconds, rising=True):
    """Souffle qui monte (ou descend) : bandes de bruit successives."""
    out = np.zeros(int(RATE * seconds))
    steps = 12
    for index in range(steps):
        alpha = index / (steps - 1)
        center = 300 + (2500 if rising else 2500 * (1 - alpha)) * (alpha if rising else 1)
        piece = band_noise(rng, seconds / steps * 1.5, center * 0.7, center * 1.4)
        start = int(len(out) * index / steps)
        end = min(len(out), start + len(piece))
        out[start:end] += piece[: end - start] * np.hanning(end - start)
    return out * (env(seconds, seconds * 0.6, 0.1) if rising else env(seconds, 0.05, seconds * 0.6))


def wind(rng, seconds):
    slow = 0.6 + 0.4 * np.sin(2 * np.pi * 0.35 * t_axis(seconds))
    return band_noise(rng, seconds, 150, 900) * slow * env(seconds, 0.4, 0.4) * 0.5


def waves(rng, seconds):
    swell = 0.5 + 0.5 * np.sin(2 * np.pi * 0.25 * t_axis(seconds)) ** 2
    return band_noise(rng, seconds, 80, 1200) * swell * env(seconds, 0.5, 0.5) * 0.6


def seagull(rng):
    seconds = 0.45
    t = t_axis(seconds)
    freq = 1900 - 700 * t / seconds + 60 * np.sin(2 * np.pi * 18 * t)
    return np.sin(2 * np.pi * np.cumsum(freq) / RATE) * env(seconds, 0.03, 0.2) * 0.3


def splash(rng, strength=1.0):
    seconds = 1.0
    out = band_noise(rng, seconds, 400, 6000) * np.exp(-t_axis(seconds) / 0.2)
    return strength * out


def bubbles(rng, seconds):
    out = np.zeros(int(RATE * seconds))
    for _ in range(int(seconds * 14)):
        f = rng.uniform(500, 1400)
        piece_s = 0.06
        t = t_axis(piece_s)
        blip = np.sin(2 * np.pi * np.cumsum(f * (1 + 1.5 * t / piece_s)) / RATE) * np.exp(-t / 0.02)
        start = int(rng.uniform(0, seconds - piece_s) * RATE)
        out[start : start + len(blip)] += blip * 0.3
    return out


def crowd_ooh(rng, seconds=1.6):
    """Foule qui fait « oooh » : bruit dans la bande des voyelles, qui monte et retombe."""
    voice = band_noise(rng, seconds, 250, 1100) + 0.6 * band_noise(rng, seconds, 600, 900)
    return voice * env(seconds, 0.4, 0.8) * 0.5


def applause(rng, seconds=1.6):
    out = np.zeros(int(RATE * seconds))
    for _ in range(int(seconds * 45)):
        clap = band_noise(rng, 0.03, 1000, 7000) * np.exp(-t_axis(0.03) / 0.006)
        start = int(rng.uniform(0, seconds - 0.03) * RATE)
        out[start : start + len(clap)] += clap * rng.uniform(0.2, 0.5)
    return out * env(seconds, 0.2, 0.6)


def fireworks(rng, seconds=1.8, count=6):
    out = np.zeros(int(RATE * seconds))
    for _ in range(count):
        start = int(rng.uniform(0, seconds - 0.6) * RATE)
        pop = crack(rng, 0.2) * 0.8
        out[start : start + len(pop)] += pop
        crackle = band_noise(rng, 0.5, 2000, 9000) * (rng.random(int(RATE * 0.5)) > 0.97) * 0.8
        c0 = start + len(pop)
        out[c0 : c0 + len(crackle)] += crackle[: max(0, len(out) - c0)]
    return out


def clatter(rng, seconds=1.4, count=10):
    """Dominos qui retombent un à un."""
    out = np.zeros(int(RATE * seconds))
    for _ in range(count):
        f = rng.uniform(1700, 3200)
        hit = np.sin(2 * np.pi * f * t_axis(0.12)) * np.exp(-t_axis(0.12) / 0.02) * rng.uniform(0.2, 0.5)
        start = int(rng.uniform(0, seconds - 0.12) * RATE)
        out[start : start + len(hit)] += hit
    return out


def footstep(rng, strength=1.0):
    return drum(rng, 70, 0.5 * strength, 0.2) + band_noise(rng, 0.2, 200, 1500) * np.exp(-t_axis(0.2) / 0.03) * 0.3


def squeak(rng):
    seconds = 0.15
    t = t_axis(seconds)
    return np.sin(2 * np.pi * np.cumsum(2600 + 800 * t / seconds) / RATE) * env(seconds, 0.01, 0.05) * 0.25


def heartbeat(rng):
    out = np.zeros(int(RATE * 0.6))
    for start in (0, 0.22):
        thump = drum(rng, 55, 0.5, 0.25)
        s = int(start * RATE)
        out[s : s + len(thump)] += thump
    return out


def crickets(rng, seconds):
    t = t_axis(seconds)
    pulse = (np.sin(2 * np.pi * 14 * t) > 0.6) * (np.sin(2 * np.pi * 0.8 * t) > -0.2)
    return np.sin(2 * np.pi * 4600 * t) * pulse * 0.12


def sweep_up(seconds, low, high):
    t = t_axis(seconds)
    freq = low * (high / low) ** (t / seconds)
    return np.sin(2 * np.pi * np.cumsum(freq) / RATE) * env(seconds, 0.02, 0.1)


NOTE = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}


def hz(name):
    return 440.0 * 2 ** ((NOTE[name[0]] + (int(name[-1]) - 4) * 12) / 12)


def tune(track, start, notes, step, instrument, gain=1.0):
    for index, name in enumerate(notes):
        if name != "-":
            for part in name.split("+"):
                track.at(start + index * step, instrument(hz(part), step * 1.2, track.rng), gain)


# --- Pistes -------------------------------------------------------------------------------

def kout_tonne(tr, seconds, impact, long):
    if long:
        tr.at(0, wind(tr.rng, 1.2), 0.5)
    tr.at(max(0, impact - 0.9), whoosh(tr.rng, 0.9), 0.8)
    tr.at(impact, impact_hit(tr.rng, 1.2))
    tr.at(impact, band_noise(tr.rng, 2.2, 40, 400) * np.exp(-t_axis(2.2) / 0.8), 0.8)  # tonnerre qui roule
    tr.at(impact + 0.3, clatter(tr.rng, 1.4, 12), 0.6)
    tr.at(impact + 0.4, crowd_ooh(tr.rng), 0.5)
    tr.at(seconds - 1.2, applause(tr.rng, 1.2), 0.6)


def ti_jean(tr, seconds, impact, long):
    fly_end = 3.8 if long else 1.4
    fall = 4.6 if long else 1.7
    if long:
        tune(tr, 0, ["G5", "A5", "C6", "A5", "G5", "E5", "G5", "-"], 0.1, flute, 0.5)  # flûte espiègle
        for i in range(8):
            tr.at(i * 0.1, wood_click(tr.rng), 0.3)
        tr.at(0.8, wind(tr.rng, impact - 0.9), 0.3)
    tr.at(impact, impact_hit(tr.rng, 0.8))
    tr.at(impact, whoosh(tr.rng, fly_end - impact, rising=False), 0.9)  # la table s'éloigne
    tr.at(fly_end, bell(hz("E7"), 1.0), 0.7)  # « DING ! »
    tr.at(fall, sweep_up(0.7, 1800, 500)[::-1].copy(), 0.4)  # sifflement qui descend
    tr.at(seconds - 0.25, drum(tr.rng, 120, 0.6, 0.2), 0.5)  # petit « pof »
    tr.at(seconds - 0.3, applause(tr.rng, 0.6), 0.3)


def tantie_pilon(tr, seconds, impact, long):
    if long:
        radio = np.zeros(int(RATE * 1.0))
        for i, name in enumerate(["C5", "E5", "G5", "E5", "D5", "F5", "A5", "-"]):
            if name != "-":
                tone = flute(hz(name), 0.14, tr.rng)
                s = int(i * 0.12 * RATE)
                radio[s : s + len(tone)] += tone
        radio += band_noise(tr.rng, 1.0, 2000, 6000) * 0.08  # grésillement de vieille radio
        tr.at(0, radio, 0.5)
        tr.at(1.0, band_noise(tr.rng, 0.5, 200, 900) * env(0.5, 0.1, 0.2), 0.4)  # grincement
        tr.at(1.8, sweep_up(impact - 1.9, 60, 140), 0.5)  # bourdonnement qui monte
    tr.at(impact, impact_hit(tr.rng, 1.3))
    tr.at(impact + 0.3, crack(tr.rng, 0.6), 0.9)  # « KRAAK ! »
    tr.at(impact + 0.5, clatter(tr.rng, 1.6, 16), 0.7)
    tr.at(seconds - 1.0, applause(tr.rng, 1.0), 0.6)


def la_ka(tr, seconds, impact, long):
    beats = [0.9, 1.3, 1.7, 2.0, 2.2, 2.4, 2.6, 2.8, 2.95, 3.1, 3.25, 3.35] if long else [0.15, 0.3, 0.45]
    for i, beat in enumerate(beats):
        tr.at(beat, drum(tr.rng, 95 if i % 3 == 0 else 210, 0.9))
        if long and i >= 6:  # le deuxième tambour répond, le rythme double
            tr.at(beat + 0.07, drum(tr.rng, 260, 0.4), 0.6)
    tr.at(impact, drum(tr.rng, 60, 2.0, 1.2))
    tr.at(impact, impact_hit(tr.rng, 1.0), 0.8)
    tr.at(impact + 0.3, clatter(tr.rng, 1.4, 14), 0.6)
    tr.at(seconds - 1.0, drum(tr.rng, 110, 1.0))  # « BA… »
    tr.at(seconds - 0.85, drum(tr.rng, 80, 1.2))  # « …DOUM ! »
    tr.at(seconds - 0.9, applause(tr.rng, 0.9), 0.5)


def pecheur(tr, seconds, impact, long):
    pull = 4.3 if long else 1.5
    splash_at = 5.5 if long else 2.0
    if long:
        tr.at(0, waves(tr.rng, 2.2), 0.6)
        tr.at(0.3, seagull(tr.rng))
        tr.at(1.1, seagull(tr.rng), 0.7)
        for i in range(4):
            tr.at(1.2 + i * 0.15, bell(hz("A6"), 0.2, 0.15))  # plombs qui cliquettent
    tr.at(impact, crack(tr.rng, 0.3), 0.8)
    tr.at(impact, splash(tr.rng, 0.8))
    tr.at(impact, cymbal(tr.rng, 1.2), 0.5)
    tr.at(impact + 0.1, whoosh(tr.rng, pull - impact, rising=False), 0.4)  # « foum »
    tr.at(pull, band_noise(tr.rng, splash_at - pull, 40, 500) * env(splash_at - pull, 0.2, 0.2), 0.8)
    tr.at(pull, bubbles(tr.rng, splash_at - pull), 0.8)
    tr.at(splash_at, splash(tr.rng, 1.3))
    tr.at(splash_at + 0.4, seagull(tr.rng))
    tr.at(seconds - 0.9, applause(tr.rng, 0.9), 0.5)


def tonton_dunk(tr, seconds, impact, long):
    land = 13.4 if long else 1.6  # = _TontonMoves
    if long:
        # 0 - 1,5 : il se lève sans un mot (chaise qui racle, vent faible)
        tr.at(0.3, band_noise(tr.rng, 0.5, 300, 1500) * env(0.5, 0.05, 0.25), 0.4)
        tr.at(0, wind(tr.rng, 3.0), 0.35)
        # 1,5 - 3 : regard sous le bakoua, le vent monte, un coup de cœur
        tr.at(1.5, wind(tr.rng, 1.8), 0.6)
        tr.at(2.2, heartbeat(tr.rng), 0.7)
        # 3 - 6,5 : dix pas qui accélèrent, le tambour bat avec eux, les dominos tremblent
        for i, step in enumerate([3.0, 3.5, 3.95, 4.35, 4.7, 5.0, 5.3, 5.6, 5.9, 6.2]):
            tr.at(step, footstep(tr.rng, 0.6 + i * 0.05))
            tr.at(step, drum(tr.rng, 70, 0.4 + i * 0.05), 0.6)
            tr.at(step + 0.05, clatter(tr.rng, 0.3, 2), 0.25)
        # 6,5 : arrêt net, « clac » du domino, il tourne sur son doigt
        tr.at(6.5, wood_click(tr.rng), 1.0)
        tr.at(6.6, whoosh(tr.rng, 1.3, rising=False), 0.25)
        # 8 - 9 : la transformation : l'aura s'enflamme, grondement qui monte, éclairs
        tr.at(8.0, sweep_up(1.5, 70, 240), 0.55)
        tr.at(8.0, band_noise(tr.rng, 1.6, 80, 600) * env(1.6, 0.5, 0.3), 0.7)
        tr.at(8.0, bell(hz("D5"), 1.4, 0.5))
        for i in range(8):
            tr.at(8.1 + i * 0.11, crack(tr.rng, 0.06), 0.25)  # crépitement électrique
        # 9,55 : il se ramasse, le sol craque ; puis le silence d'une fraction de seconde
        tr.at(9.55, drum(tr.rng, 45, 1.0, 0.4))
        tr.at(9.55, crack(tr.rng, 0.25), 0.6)
        # 9,75 : DÉTENTE : boum, onde de choc, il s'arrache vers le ciel
        tr.at(9.75, impact_hit(tr.rng, 0.9))
        tr.at(9.75, whoosh(tr.rng, 1.05), 0.9)
        tr.at(9.8, clatter(tr.rng, 0.4, 6), 0.4)
        # 10,8 - 11,9 : dans le ciel, au ralenti : vent qui siffle, un battement de cœur, le salto
        tr.at(10.8, wind(tr.rng, 1.2), 0.5)
        tr.at(10.9, heartbeat(tr.rng), 0.6)
        tr.at(10.4, whoosh(tr.rng, 1.2, rising=False), 0.3)
        # 11,9 - 12,5 : il plonge : le souffle qui monte jusqu'à l'impact
        tr.at(11.9, whoosh(tr.rng, impact - 11.9), 1.0)
        tr.at(11.9, sweep_up(impact - 11.9, 200, 900), 0.4)
    else:
        leap, on_table, spring, apex = 0.15, 0.5, 0.62, 0.98
        tr.at(0.02, band_noise(tr.rng, 0.3, 300, 1500) * env(0.3, 0.03, 0.15), 0.4)  # la chaise qui part
        tr.at(leap, whoosh(tr.rng, on_table - leap), 0.5)
        tr.at(on_table, drum(tr.rng, 65, 1.2, 0.6))
        tr.at(on_table, drum(tr.rng, 230, 0.8, 0.25), 0.8)  # le bois de la table encaisse
        tr.at(on_table + 0.02, clatter(tr.rng, 0.4, 8), 0.6)
        tr.at(spring, drum(tr.rng, 55, 0.9, 0.7))
        tr.at(spring, whoosh(tr.rng, apex - spring), 0.7)
    # impact : la table explose, les dominos retombent partout
    tr.at(impact, impact_hit(tr.rng, 1.5))
    tr.at(impact + 0.15, crack(tr.rng, 0.6), 0.9)
    tr.at(impact + 0.25, clatter(tr.rng, 1.8, 22), 0.7)
    tr.at(impact + 0.4, crowd_ooh(tr.rng, 1.6), 0.7)
    # il retombe accroupi
    tr.at(land, drum(tr.rng, 50, 1.1, 0.5))
    tr.at(land, band_noise(tr.rng, 0.6, 100, 900) * np.exp(-t_axis(0.6) / 0.15), 0.5)  # poussière
    # pose finale : riff de tambour festif et applaudissements
    riff = seconds - (1.6 if long else 1.0)
    for i in range(8 if long else 6):
        tr.at(riff + i * 0.12, drum(tr.rng, 180 if i % 2 else 110, 0.6))
    tr.at(riff, applause(tr.rng, 1.6 if long else 1.0), 0.6)


def capitaine_yole(tr, seconds, impact, long):
    crash = 5.2 if long else 1.8
    tr.at(0, waves(tr.rng, seconds), 0.5)
    tr.at(0, wind(tr.rng, seconds), 0.5)
    start = 1.0 if long else 0.0
    beat = 0.32
    t = start
    while t < impact - 0.05:  # tambours de course qui accélèrent
        tr.at(t, drum(tr.rng, 120, 0.6))
        beat = max(0.12, beat * 0.9)
        t += beat
    if long:
        tr.at(2.0, band_noise(tr.rng, 0.6, 150, 700) * env(0.6, 0.1, 0.3), 0.5)  # le mât craque
    tr.at(impact, crack(tr.rng, 0.4))  # claquement de voile
    tr.at(impact, boom(tr.rng, 1.2, 1.0))
    tr.at(impact, whoosh(tr.rng, crash - impact), 0.8)
    for i in range(int((crash - impact) / 0.12)):
        tr.at(impact + i * 0.12, drum(tr.rng, 130, 0.7))
    tr.at(crash, splash(tr.rng, 1.4))
    tr.at(crash, crack(tr.rng, 0.5), 0.8)
    tr.at(crash + 0.2, clatter(tr.rng, 1.0, 10), 0.5)
    tr.at(seconds - 0.8, applause(tr.rng, 0.8), 0.6)


def soucougnan(tr, seconds, impact, long):
    enter = 1.0 if long else 0
    swell = 4.2 if long else 1.2
    pop = 5.0 if long else 1.5
    if long:
        tr.at(0, crickets(tr.rng, 1.2), 0.8)
        tr.at(0.2, heartbeat(tr.rng), 0.5)
        tr.at(1.6, sweep_up(impact - 1.7, 300, 900), 0.3)  # souffle qui monte
    for i in range(6 if long else 3):
        tr.at(enter + i * 0.25, bell(hz("E6") * (1 + 0.06 * i), 0.4, 0.4))  # clochettes du zigzag
    tr.at(impact, sweep_up(0.6, 400, 3000), 0.8)  # « FWIIIP ! »
    tr.at(impact, boom(tr.rng, 0.8, 0.5))
    tr.at(impact + 0.2, clatter(tr.rng, swell - impact, 12), 0.5)
    for i in range(5):
        tr.at(impact + 0.2 + i * (swell - impact) / 5, bell(hz("A6") * (1 + 0.1 * i), 0.3, 0.3))
    tr.at(pop, crack(tr.rng, 0.25))  # « POP ! »
    tr.at(pop, fireworks(tr.rng, 1.5, 6), 0.8)
    tr.at(pop + 0.2, bell(hz("C7"), 0.8, 0.4))


def vaval(tr, seconds, impact, long):
    if long:
        tr.at(0, band_noise(tr.rng, 1.2, 30, 200) * env(1.2, 0.4, 0.4), 0.8)  # grondement sourd
        for i in range(3):
            tr.at(0.2 + i * 0.35, drum(tr.rng, 45, 0.8, 0.5))  # pas lointains
        tune(tr, 1.0, ["C3", "-", "G2", "-"], 0.25, brass, 0.6)  # trombone grave
    t = 1.0 if long else 0.0
    while t < impact - 0.2:  # tambours de carnaval qui approchent
        tr.at(t, drum(tr.rng, 110, 0.4 + 0.3 * t / impact))
        tr.at(t + 0.12, drum(tr.rng, 220, 0.3))
        t += 0.25
    tr.at(max(0, impact - 0.2), sweep_up(0.15, 2200, 2400), 0.3)  # note de sifflet
    tr.at(impact, impact_hit(tr.rng, 1.4))
    tune(tr, impact + 0.2, ["C4+E4+G4", "-", "D4+F4+A4", "C4+E4+G4", "G4+B4+D5", "C5+E5+G5"], 0.22, brass, 0.6)
    for i in range(int((seconds - impact - 0.3) / 0.25)):
        tr.at(impact + 0.2 + i * 0.25, drum(tr.rng, 110 if i % 2 else 200, 0.6))
    tr.at(impact + 0.3, fireworks(tr.rng, 2.2, 9), 0.7)
    tr.at(seconds - 1.0, drum(tr.rng, 60, 1.2, 0.9))  # dernier coup de tambour


BUILDERS = {
    "kout_tonne": kout_tonne,
    "ti_jean": ti_jean,
    "tantie_pilon": tantie_pilon,
    "la_ka": la_ka,
    "pecheur": pecheur,
    "tonton_dunk": tonton_dunk,
    "capitaine_yole": capitaine_yole,
    "soucougnan": soucougnan,
    "vaval": vaval,
}


def build_all():
    """Renvoie { "<id>_long": échantillons, "<id>_short": échantillons }."""
    tracks = {}
    for index, (finisher_id, build) in enumerate(BUILDERS.items()):
        for version, (seconds, impact) in zip(("long", "short"), TIMINGS[finisher_id]):
            track = Track(seconds, impact, seed=3000 + index * 2 + (version == "short"))
            build(track, seconds, impact, version == "long")
            tracks[f"{finisher_id}_{version}"] = track.finish()
    return tracks
