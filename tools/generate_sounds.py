"""Génère les sons originaux du jeu (aucun échantillon externe) dans assets/sounds/.

Usage : python tools/generate_sounds.py

Chaque son correspond à une clé de EffectsConfig.SOUND_IDS. Après génération :
importer les fichiers dans Roblox (Studio > Asset Manager > Import), copier chaque
identifiant obtenu et le coller dans src/client/Controllers/EffectsConfig.luau.

Synthèse simple avec numpy : bruits filtrés et résonances pour le bois et les dominos,
timbre de steelpan pour les petits jingles. Hasard à graine fixe : résultat identique
à chaque génération.
"""

import os
import wave

import numpy as np

RATE = 44100
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")
rng = np.random.default_rng(2026)


def silence(seconds):
    return np.zeros(int(RATE * seconds))


def time_axis(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def decay(seconds, tau):
    return np.exp(-time_axis(seconds) / tau)


def mix_at(base, sound, start):
    """Ajoute sound dans base à partir de start secondes (agrandit base si besoin)."""
    begin = int(RATE * start)
    end = begin + len(sound)
    if end > len(base):
        base = np.concatenate([base, np.zeros(end - len(base))])
    base[begin:end] += sound
    return base


def lowpass(signal, cutoff):
    """Passe-bas du premier ordre (suffisant pour adoucir un bruit)."""
    alpha = 1 - np.exp(-2 * np.pi * cutoff / RATE)
    out = np.zeros_like(signal)
    acc = 0.0
    for i, value in enumerate(signal):
        acc += alpha * (value - acc)
        out[i] = acc
    return out


def highpass(signal, cutoff):
    return signal - lowpass(signal, cutoff)


def resonance(freq, seconds, tau, amp=1.0):
    t = time_axis(seconds)
    return amp * np.sin(2 * np.pi * freq * t) * np.exp(-t / tau)


def finish(signal, peak_db=-1.0, fade=0.01):
    """Fondu de fin, normalisation, conversion 16 bits."""
    n = min(len(signal), int(RATE * fade))
    if n > 0:
        signal[-n:] *= np.linspace(1, 0, n)
    peak = np.max(np.abs(signal)) or 1.0
    signal = signal / peak * (10 ** (peak_db / 20))
    return (signal * 32767).astype(np.int16)


# --- Sons de table -----------------------------------------------------------

def domino_hit(strength=1.0, seconds=0.35):
    """Domino claqué sur une table en bois : clic sec + résonance du domino + bruit sourd du bois."""
    click = highpass(rng.standard_normal(int(RATE * 0.006)), 2500) * np.hanning(int(RATE * 0.006))
    body = (
        resonance(1850, seconds, 0.03, 0.6)
        + resonance(3100, seconds, 0.018, 0.35)
        + resonance(920, seconds, 0.045, 0.5)
    )
    thump = resonance(115, seconds, 0.06, 0.9) + resonance(180, seconds, 0.05, 0.5)
    noise = lowpass(rng.standard_normal(int(RATE * seconds)), 1800) * decay(seconds, 0.02) * 0.8
    sound = body + thump * strength + noise
    return mix_at(sound, click * 1.5, 0)


def knock(seconds=0.22):
    """Coup de phalange sur le bois."""
    wood = resonance(230, seconds, 0.05, 1.0) + resonance(470, seconds, 0.035, 0.6) + resonance(820, seconds, 0.02, 0.3)
    noise = lowpass(rng.standard_normal(int(RATE * seconds)), 1200) * decay(seconds, 0.012) * 0.7
    return wood + noise


def clack():
    return domino_hit(1.0)


def toc_toc():
    sound = silence(0.5)
    sound = mix_at(sound, knock(), 0.0)
    sound = mix_at(sound, knock() * 0.85, 0.17)
    return sound


def deal():
    """Mélange : une série de petits chocs de dominos qui glissent."""
    sound = silence(0.9)
    times = np.sort(rng.uniform(0.0, 0.7, 11))
    for index, start in enumerate(times):
        level = 0.25 + 0.35 * rng.random()
        sound = mix_at(sound, domino_hit(0.3, 0.12) * level, start)
    slide = lowpass(rng.standard_normal(len(sound)), 900) * 0.06
    return sound + slide * np.hanning(len(sound))


def invalid():
    """« Bonk » sourd et court : ce domino ne va pas."""
    seconds = 0.18
    t = time_axis(seconds)
    freq = 190 - 60 * t / seconds
    phase = 2 * np.pi * np.cumsum(freq) / RATE
    return np.sin(phase) * np.exp(-t / 0.05) + 0.3 * np.sin(2 * phase) * np.exp(-t / 0.03)


# --- Jingles au steelpan -----------------------------------------------------

def note(name):
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    letter, octave = name[0], int(name[-1])
    semitones = names[letter] + (octave - 4) * 12
    return 440.0 * 2 ** (semitones / 12)


def steelpan(freq, seconds=0.6, amp=1.0):
    """Timbre de steelpan : attaque vive, partiels proches de 1, 2 et 3, léger battement."""
    t = time_axis(seconds)
    env = (1 - np.exp(-t / 0.004)) * np.exp(-t / 0.28)
    tone = (
        np.sin(2 * np.pi * freq * t)
        + 0.55 * np.sin(2 * np.pi * freq * 2.01 * t)
        + 0.25 * np.sin(2 * np.pi * freq * 3.0 * t) * np.exp(-t / 0.08)
        + 0.15 * np.sin(2 * np.pi * (freq * 1.003) * t)
    )
    return amp * tone * env


def melody(notes, step, tail=0.6, amp=1.0):
    sound = silence(step * len(notes) + tail)
    for index, name in enumerate(notes):
        for part in name.split("+"):  # accord : "C5+E5"
            sound = mix_at(sound, steelpan(note(part), tail + 0.2, amp), index * step)
    return sound


def my_turn():
    return melody(["E5", "A5"], 0.11, 0.45, 0.7)


def round_win():
    return melody(["C5", "E5", "G5", "C6"], 0.09, 0.6)


def round_lose():
    return melody(["G4", "E4", "C4"], 0.14, 0.55, 0.8)


def match_win():
    return melody(["G4", "C5", "E5", "G5", "E5", "C5+E5+G5+C6"], 0.11, 0.9)


def cochon():
    """Petit grognement comique (deux « groin » nasillards qui descendent), jamais vulgaire."""
    def grunt(seconds, start_freq, end_freq):
        t = time_axis(seconds)
        freq = start_freq + (end_freq - start_freq) * t / seconds
        phase = 2 * np.pi * np.cumsum(freq) / RATE
        saw = 2 * ((phase / (2 * np.pi)) % 1) - 1
        nasal = lowpass(saw, 1400) + 0.4 * np.sin(phase * 3)
        env = np.sin(np.pi * t / seconds) ** 0.6
        return nasal * env

    sound = silence(0.6)
    sound = mix_at(sound, grunt(0.16, 330, 240), 0.0)
    sound = mix_at(sound, grunt(0.22, 300, 190) * 0.9, 0.22)
    return sound


def chat_pop():
    """« Plop » de bulle de tchatche : petite goutte qui monte, joué quand la phrase n'a pas de voix."""
    seconds = 0.14
    t = time_axis(seconds)
    freq = 520 + 900 * (t / seconds) ** 0.7
    phase = 2 * np.pi * np.cumsum(freq) / RATE
    env = (1 - np.exp(-t / 0.003)) * np.exp(-t / 0.04)
    return (np.sin(phase) + 0.2 * np.sin(2 * phase)) * env


def table_break():
    """Casse de table : éclair (craquement), grand boum, bois qui éclate, dominos qui retombent."""
    seconds = 2.6
    base = silence(seconds)
    crack = highpass(rng.standard_normal(int(RATE * 0.25)), 1500) * decay(0.25, 0.035) * 1.4
    base = mix_at(base, crack, 0)
    boom = resonance(52, 1.8, 0.45, 1.6) + resonance(78, 1.8, 0.3, 1.0) + resonance(36, 1.8, 0.6, 0.8)
    rumble = lowpass(rng.standard_normal(int(RATE * 1.8)), 220) * decay(1.8, 0.5) * 1.2
    base = mix_at(base, boom + rumble, 0.04)
    # éclats de bois : coups secs aléatoires, de plus en plus espacés
    for index in range(9):
        start = 0.05 + 0.5 * (index / 9) ** 1.4 + rng.uniform(0, 0.03)
        base = mix_at(base, knock(0.18) * rng.uniform(0.5, 1.0), start)
    # dominos qui retombent sur le sol
    for index in range(12):
        start = 0.55 + rng.uniform(0, 1.5)
        base = mix_at(base, domino_hit(rng.uniform(0.2, 0.6), 0.25) * rng.uniform(0.25, 0.55), start)
    return base


SOUNDS = {
    "clack": clack,
    "tocToc": toc_toc,
    "deal": deal,
    "myTurn": my_turn,
    "invalid": invalid,
    "roundWin": round_win,
    "roundLose": round_lose,
    "matchWin": match_win,
    "cochon": cochon,
    "chatPop": chat_pop,
    "tableBreak": table_break,
}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for name, build in SOUNDS.items():
        samples = finish(build())
        path = os.path.join(OUT_DIR, f"{name}.wav")
        with wave.open(path, "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(samples.tobytes())
        print(f"{name:10s} {len(samples) / RATE:5.2f} s  pic {np.max(np.abs(samples)) / 32767:.2f}  -> {os.path.normpath(path)}")


def main_finishers():
    """Bandes-son des coups finals (tools/finisher_sounds.py) dans assets/sounds/finishers/."""
    import finisher_sounds

    out_dir = os.path.join(OUT_DIR, "finishers")
    os.makedirs(out_dir, exist_ok=True)
    for name, samples in finisher_sounds.build_all().items():
        path = os.path.join(out_dir, f"{name}.wav")
        with wave.open(path, "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(samples.tobytes())
        print(f"{name:22s} {len(samples) / RATE:5.2f} s  -> {os.path.normpath(path)}")


if __name__ == "__main__":
    main()
    main_finishers()
