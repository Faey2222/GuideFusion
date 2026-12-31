"""Synthesizes every sound of the interface. Needs numpy and soundfile.

    python tools/build_sounds.py

All sounds are GuideFusion's own: soft bells made of a few decaying partials, and short
wooden ticks. Nothing is sampled or taken from anywhere.
"""
from __future__ import annotations

from pathlib import Path

import numpy as np
import soundfile

SOUNDS = Path(__file__).resolve().parent.parent / "Sounds"
RATE = 44100
# Twice the strengths below, which were set by ear but too quiet beside the sounds of the game. The strongest is at 0.44.
LOUDNESS = 2
Wave = np.ndarray
NOTES = {name: 440 * 2 ** (step / 12) for name, step in {
    "D4": -7, "G4": -2, "A4": 0, "B4": 2, "C5": 3, "D5": 5, "E5": 7, "F#5": 9, "G5": 10, "G#5": 11,
    "A5": 12, "B5": 14, "D6": 17, "E6": 19}.items()}
# Partials of a small bell: frequency ratio, strength, how fast it fades.
BELL = ((1, 1.0, 1.0), (2.0, 0.45, 1.7), (3.01, 0.2, 2.6), (4.2, 0.1, 4.0), (5.4, 0.05, 6.0))


def seconds(length: float) -> Wave:
    return np.arange(int(length * RATE)) / RATE


def bell(note: str, length: float) -> Wave:
    t = seconds(length)
    tone = sum(strength * np.sin(2 * np.pi * NOTES[note] * ratio * t) * np.exp(-5 * fade * t / length)
               for ratio, strength, fade in BELL)
    return tone * np.minimum(1, t / 0.006)


def tick(frequency: float, length: float) -> Wave:
    """A soft knock that falls a little in pitch."""
    t = seconds(length)
    pitch = frequency * (1 + 0.35 * np.exp(-t * 180))
    return np.sin(2 * np.pi * np.cumsum(pitch) / RATE) * np.exp(-t * 7 / length) * np.minimum(1, t / 0.0015)


def breath(length: float, isRising: bool) -> Wave:
    """Air: noise through a filter that opens or closes."""
    t = seconds(length) / length
    noise = np.random.default_rng(7).normal(size=t.size)
    share = t if isRising else 1 - t
    result, state = np.empty(t.size), 0.0
    for i, (value, opening) in enumerate(zip(noise, 0.02 + 0.16 * share)):
        state += opening * (value - state)
        result[i] = state
    return result * np.sin(np.pi * t) ** 2


def mix(*parts: tuple[float, float, Wave]) -> Wave:
    """Start in seconds, strength, sound."""
    size = max(int(start * RATE) + wave.size for start, _, wave in parts)
    result = np.zeros(size)
    for start, strength, wave in parts:
        first = int(start * RATE)
        result[first:first + wave.size] += strength * wave
    return result


def room(wave: Wave, length: float = 0.5, share: float = 0.16) -> Wave:
    """A little stereo room around a sound."""
    random = np.random.default_rng(3)
    t = seconds(length)
    sides = []
    for _ in range(2):
        tail = random.normal(size=t.size) * np.exp(-7 * t / length)
        tail = np.convolve(tail, np.ones(12) / 12, "same")
        wet = np.convolve(wave, tail / np.sqrt(np.sum(tail ** 2)))
        sides.append(np.pad(wave, (0, wet.size - wave.size)) + share * wet)
    return np.stack(sides, axis=1)


def save(name: str, wave: Wave, peak: float) -> None:
    fade = np.minimum(1, np.arange(len(wave))[::-1] / (0.02 * RATE))
    wave = wave * (fade[:, None] if wave.ndim == 2 else fade)
    soundfile.write(SOUNDS / f"{name}.ogg", wave / np.max(np.abs(wave)) * peak * LOUDNESS, RATE, format="OGG", subtype="VORBIS")


def main() -> None:
    SOUNDS.mkdir(exist_ok=True)
    save("tab", tick(620, 0.07), 0.22)
    save("switch", mix((0, 0.7, tick(700, 0.05)), (0.045, 1, tick(1050, 0.07))), 0.24)
    save("open", room(mix((0, 1.2, breath(0.3, True)), (0.06, 0.4, bell("D5", 0.5)), (0.14, 0.5, bell("A5", 0.6)))), 0.3)
    save("close", room(mix((0, 1.2, breath(0.26, False)), (0.02, 0.4, bell("A5", 0.4)), (0.1, 0.4, bell("D5", 0.5)))), 0.24)
    save("task", room(bell("A5", 0.45)), 0.26)
    save("step", room(mix((0, 0.8, bell("E5", 0.7)), (0.11, 1, bell("B5", 0.9)))), 0.38)
    # A quest taken: two notes up, short. A quest handed in: a small chord that opens.
    save("accept", room(mix((0, 0.8, bell("D5", 0.4)), (0.07, 0.8, bell("G5", 0.55)))), 0.3)
    save("turnin", room(mix((0, 0.7, bell("G4", 0.9)), (0.05, 0.7, bell("B4", 0.9)), (0.1, 0.7, bell("D5", 0.9)),
                            (0.2, 1, bell("G5", 1.1)))), 0.38)
    save("back", room(mix((0, 0.6, bell("E5", 0.3)), (0.08, 0.6, bell("B4", 0.45)))), 0.22)
    save("notice", room(mix((0, 1, tick(330, 0.12)), (0.13, 1, tick(262, 0.16)))), 0.3)
    # A friendly question: up, and back to where it began.
    save("leftover", room(mix((0, 0.8, bell("A5", 0.5)), (0.12, 0.9, bell("D6", 0.6)), (0.26, 0.7, bell("A5", 0.9)))), 0.36)
    save("finished", room(mix((0, 0.8, bell("D5", 0.8)), (0.12, 0.8, bell("F#5", 0.8)), (0.24, 0.8, bell("A5", 0.9)),
                              (0.4, 0.9, bell("D6", 1.6)), (0.4, 0.6, bell("D4", 1.6)), (0.4, 0.5, bell("A4", 1.6))), 0.9), 0.44)
    save("start", room(mix((0, 0.9, bell("D4", 1.3)), (0.08, 0.8, bell("A4", 1.2)), (0.16, 0.8, bell("D5", 1.2)),
                           (0.26, 0.9, bell("F#5", 1.3))), 0.8), 0.42)
    save("adapted", room(mix((0, 0.7, bell("B4", 0.8)), (0.09, 0.8, bell("E5", 0.8)), (0.18, 0.9, bell("G#5", 1.0)))), 0.36)
    save("arrived", room(mix((0, 0.8, bell("G4", 0.9)), (0.1, 0.8, bell("C5", 0.9)), (0.2, 0.8, bell("E5", 0.9)),
                             (0.32, 1, bell("G5", 1.2))), 0.8), 0.42)


if __name__ == "__main__":
    main()
