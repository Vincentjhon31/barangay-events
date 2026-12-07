"""Generate candidate notification sounds with ElevenLabs Sound Effects.

Makes short sample tones for each kind of notification (new event, event
reminder/update, chat) so they can be compared before one is chosen for
the app. Every sample is processed the same way, so they sound equally
loud and none of them drags on:

  * leading/trailing silence trimmed
  * capped at the kind's maximum length, with a soft fade-out
  * loudness evened out (loudest 400 ms at about -18 dBFS RMS, peaks kept
    under -1 dBFS), so no tone is much louder or softer than another

Output: one 16-bit mono WAV per sample plus index.html (open it in a
browser to listen and compare), in build/notification-sound-samples/ by
default. The current app sound is copied in for comparison.

Usage (PowerShell). The key is never stored or printed:
    $env:ELEVENLABS_API_KEY = "<your key>"   # or leave unset to be asked
    python scripts/generate_notification_sounds.py
    python scripts/generate_notification_sounds.py --only new-event-kulintang
    python scripts/generate_notification_sounds.py --variants 2
"""

from __future__ import annotations

import argparse
import array
import getpass
import html
import json
import math
import os
import shutil
import sys
import wave
from dataclasses import dataclass
from pathlib import Path

import requests

API_URL = "https://api.elevenlabs.io/v1/sound-generation"
REPO = Path(__file__).resolve().parent.parent
DEFAULT_OUT = REPO / "build" / "notification-sound-samples"
CURRENT_SOUND = REPO / "android" / "app" / "src" / "main" / "res" / "raw" / "in_app_notify.mp3"

# Loudness targets shared by every sample (see module docstring).
TARGET_RMS_DBFS = -18.0
PEAK_CEILING_DBFS = -1.0
LOUDNESS_WINDOW_S = 0.4


@dataclass(frozen=True)
class Candidate:
    id: str
    kind: str  # "new-event" | "event" | "chat"
    title: str
    prompt: str
    duration: float  # seconds asked of ElevenLabs (0.5 to 30)
    max_seconds: float  # hard cap after trimming


KINDS = {
    "new-event": ("New event posted", "Bright and a little celebratory: something new is on the calendar.", 1.6),
    "event": ("Event reminder / update", "Calm but clear: an event you follow is coming up or changed.", 1.4),
    "chat": ("Event chat message", "Lightest of the three: someone wrote in an event chat.", 0.8),
}

CANDIDATES = [
    Candidate(
        "new-event-marimba",
        "new-event",
        "Marimba rise",
        "Bright friendly two-note rising marimba chime, clean modern phone notification sound, "
        "short, dry, no echo, no reverb tail",
        1.2,
        1.6,
    ),
    Candidate(
        "new-event-glockenspiel",
        "new-event",
        "Glockenspiel sparkle",
        "Cheerful three-note ascending glockenspiel notification with a light sparkle on the last note, "
        "clean, short, soft attack",
        1.4,
        1.6,
    ),
    Candidate(
        "new-event-kulintang",
        "new-event",
        "Kulintang gong (local)",
        "Two-note rising Filipino kulintang gong chime, small bronze gongs, warm and clear, "
        "short phone notification sound, quick decay",
        1.4,
        1.6,
    ),
    Candidate(
        "event-soft-bell",
        "event",
        "Soft bell",
        "Single soft warm bell ding with a short gentle decay, calm reminder notification sound, clean, no background",
        1.2,
        1.4,
    ),
    Candidate(
        "event-double-chime",
        "event",
        "Double chime",
        "Two gentle descending wooden chime notes, calm friendly reminder notification sound, soft and clear, short",
        1.2,
        1.4,
    ),
    Candidate(
        "event-bamboo",
        "event",
        "Bamboo knock",
        "Two soft hollow bamboo knocks, warm wooden tone, calm reminder notification sound, dry, short",
        1.0,
        1.4,
    ),
    Candidate(
        "chat-bubble",
        "chat",
        "Bubble pop",
        "Soft short water-drop bubble pop, light friendly message notification sound, clean",
        0.6,
        0.8,
    ),
    Candidate(
        "chat-wood-tap",
        "chat",
        "Wood tap",
        "Quick soft double tap on a small wooden block, subtle message notification sound, dry",
        0.6,
        0.8,
    ),
]


# ---------------------------------------------------------------- audio

def dbfs_to_amp(db: float) -> float:
    return 10 ** (db / 20)


def amp_to_dbfs(amp: float) -> float:
    return 20 * math.log10(amp) if amp > 0 else -120.0


def process(samples: list[float], rate: int, max_seconds: float) -> tuple[list[float], dict]:
    """Trim, cap, fade and level one clip. Samples are floats in [-1, 1]."""
    start_threshold = dbfs_to_amp(-48)
    end_threshold = dbfs_to_amp(-55)
    start = next((i for i, s in enumerate(samples) if abs(s) > start_threshold), 0)
    start = max(0, start - int(0.005 * rate))  # keep 5 ms before the attack
    end = len(samples)
    while end > start and abs(samples[end - 1]) < end_threshold:
        end -= 1
    clip = samples[start:end]

    cap = int(max_seconds * rate)
    capped = len(clip) > cap
    clip = clip[:cap]

    # Fades: a tiny fade-in avoids a click; the fade-out is longer when the
    # natural tail was cut off, so the cut never sounds abrupt.
    fade_in = min(len(clip), int(0.003 * rate))
    for i in range(fade_in):
        clip[i] *= i / fade_in
    fade_out = min(len(clip), int((0.22 if capped else 0.04) * rate))
    for i in range(fade_out):
        clip[len(clip) - 1 - i] *= i / fade_out

    # Loudness: RMS of the loudest window, gained to the shared target,
    # without letting peaks pass the ceiling.
    window = max(1, min(len(clip), int(LOUDNESS_WINDOW_S * rate)))
    squares = [s * s for s in clip]
    running = sum(squares[:window])
    best = running
    for i in range(window, len(squares)):
        running += squares[i] - squares[i - window]
        best = max(best, running)
    rms = math.sqrt(best / window) if clip else 0.0
    peak = max((abs(s) for s in clip), default=0.0)
    if rms == 0 or peak == 0:
        return clip, {"seconds": len(clip) / rate, "rms_dbfs": -120.0, "peak_dbfs": -120.0, "peak_limited": False}

    gain = dbfs_to_amp(TARGET_RMS_DBFS) / rms
    peak_gain = dbfs_to_amp(PEAK_CEILING_DBFS) / peak
    limited = peak_gain < gain
    gain = min(gain, peak_gain)
    clip = [s * gain for s in clip]
    return clip, {
        "seconds": round(len(clip) / rate, 2),
        "rms_dbfs": round(amp_to_dbfs(rms * gain), 1),
        "peak_dbfs": round(amp_to_dbfs(peak * gain), 1),
        "peak_limited": limited,
    }


def write_wav(path: Path, samples: list[float], rate: int) -> None:
    data = array.array("h", (max(-32768, min(32767, round(s * 32767))) for s in samples))
    if sys.byteorder == "big":
        data.byteswap()
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(rate)
        out.writeframes(data.tobytes())


# ---------------------------------------------------------------- API

def generate(api_key: str, candidate: Candidate) -> tuple[list[float], int]:
    """Calls ElevenLabs and returns mono float samples and their rate.

    Asks for raw PCM so the audio can be processed without ffmpeg. 44.1 kHz
    PCM needs a higher ElevenLabs tier, so 24 kHz is the fallback.
    """
    body = {"text": candidate.prompt, "duration_seconds": candidate.duration, "prompt_influence": 0.6}
    last_error = ""
    for fmt, rate in (("pcm_44100", 44100), ("pcm_24000", 24000)):
        response = requests.post(
            API_URL,
            params={"output_format": fmt},
            headers={"xi-api-key": api_key, "Content-Type": "application/json"},
            data=json.dumps(body),
            timeout=120,
        )
        if response.ok:
            raw = array.array("h")
            raw.frombytes(response.content[: len(response.content) // 2 * 2])
            if sys.byteorder == "big":
                raw.byteswap()
            return [s / 32768 for s in raw], rate
        last_error = f"{response.status_code}: {response.text[:300]}"
        if response.status_code in (401, 429):
            break  # bad key or out of credits: no point retrying
    raise RuntimeError(last_error)


# ---------------------------------------------------------------- page

def write_index(out: Path, rows: list[dict], has_current: bool) -> None:
    sections = []
    for kind, (label, purpose, max_s) in KINDS.items():
        items = [r for r in rows if r["kind"] == kind]
        if not items:
            continue
        cards = "\n".join(
            f"""<article><h3>{html.escape(r['title'])} <code>{html.escape(r['file'])}</code></h3>
<audio controls preload="none" src="{html.escape(r['file'])}"></audio>
<p class="meta">{r['seconds']} s · loudness {r['rms_dbfs']} dBFS · peak {r['peak_dbfs']} dBFS</p>
<p class="prompt">{html.escape(r['prompt'])}</p></article>"""
            for r in items
        )
        sections.append(
            f"<section><h2>{html.escape(label)}</h2><p>{html.escape(purpose)} Max {max_s} s.</p>{cards}</section>"
        )
    current = (
        '<section><h2>Current app sound</h2><article><audio controls preload="none" src="current-in_app_notify.mp3">'
        "</audio></article></section>"
        if has_current
        else ""
    )
    (out / "index.html").write_text(
        f"""<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Notification sound samples</title>
<style>body{{font:16px system-ui;margin:0 auto;max-width:760px;padding:16px;background:#fff;color:#1b2733}}
article{{border:1px solid #d6dde4;border-radius:12px;padding:12px;margin:10px 0}}audio{{width:100%}}
.meta{{color:#52606d;font-size:14px;margin:6px 0 0}}.prompt{{color:#52606d;font-size:13px;font-style:italic}}
code{{font-size:12px;color:#52606d}}</style>
<h1>Notification sound samples</h1>
<p>Generated with ElevenLabs Sound Effects, then trimmed and leveled to the same loudness.</p>
{current}{''.join(sections)}""",
        encoding="utf-8",
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--only", nargs="*", help="candidate ids to (re)generate")
    parser.add_argument("--variants", type=int, default=1, help="takes per candidate (each one costs credits)")
    args = parser.parse_args()

    api_key = os.environ.get("ELEVENLABS_API_KEY") or getpass.getpass("ElevenLabs API key (hidden): ").strip()
    if not api_key:
        print("No API key given.", file=sys.stderr)
        return 1

    out: Path = args.out
    out.mkdir(parents=True, exist_ok=True)
    manifest_path = out / "manifest.json"
    rows: list[dict] = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else []

    chosen = [c for c in CANDIDATES if not args.only or c.id in args.only]
    if args.only and len(chosen) != len(set(args.only)):
        known = ", ".join(c.id for c in CANDIDATES)
        print(f"Unknown id in --only. Known ids: {known}", file=sys.stderr)
        return 1

    failures = 0
    for candidate in chosen:
        rows = [r for r in rows if r["id"] != candidate.id]
        for take in range(1, args.variants + 1):
            name = candidate.id if args.variants == 1 else f"{candidate.id}-{take}"
            print(f"Generating {name} ...", flush=True)
            try:
                samples, rate = generate(api_key, candidate)
            except Exception as error:  # report and keep going with the rest
                print(f"  failed: {error}", file=sys.stderr)
                failures += 1
                if str(error).startswith(("401", "429")):
                    break
                continue
            clip, stats = process(samples, rate, candidate.max_seconds)
            file = f"{name}.wav"
            write_wav(out / file, clip, rate)
            print(f"  {file}: {stats['seconds']} s, {stats['rms_dbfs']} dBFS RMS, peak {stats['peak_dbfs']} dBFS, {rate} Hz")
            rows.append(
                {
                    "id": candidate.id,
                    "kind": candidate.kind,
                    "title": candidate.title if args.variants == 1 else f"{candidate.title} (take {take})",
                    "prompt": candidate.prompt,
                    "file": file,
                    "rate": rate,
                    **stats,
                }
            )

    order = {c.id: i for i, c in enumerate(CANDIDATES)}
    rows.sort(key=lambda r: (order.get(r["id"], 99), r["file"]))
    manifest_path.write_text(json.dumps(rows, indent=2), encoding="utf-8")

    has_current = CURRENT_SOUND.exists()
    if has_current:
        shutil.copyfile(CURRENT_SOUND, out / "current-in_app_notify.mp3")
    write_index(out, rows, has_current)
    print(f"\nOpen {out / 'index.html'} to listen.")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
