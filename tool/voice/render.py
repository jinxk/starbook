"""Renders the lines in the content packs into a .starbook-voice file.

See docs/voice-packs.md for the format and the command line.
"""

import argparse
import hashlib
import importlib
import io
import json
import pathlib
import re
import sys
import unicodedata
import zipfile

import numpy as np
import soundfile as sf


# Phrases the app itself speaks, with their language. Keep in step with the app.
APP_PHRASES = [
    ("A new trophy!", "en"),
    ("You did all your good habits today!", "en"),
    ("A sticker for you!", "en"),
    ("Three new stickers!", "en"),
    ("Four new stickers!", "en"),
    ("Five new stickers!", "en"),
    ("Six new stickers!", "en"),
    ("Seven new stickers!", "en"),
    ("Eight new stickers!", "en"),
    ("Nine new stickers!", "en"),
    ("Ten new stickers!", "en"),
    ("So many new stickers!", "en"),
    ("You did your writing!", "en"),
    ("You wrote it all!", "en"),
    ("You did your numbers!", "en"),
    ("You wrote your numbers!", "en"),
    ("You practised your numbers!", "en"),
    ("You learned your letters!", "en"),
    ("You worked on your letters!", "en"),
    ("You practised your letters!", "en"),
    ("You did your reading!", "en"),
    ("You read your words!", "en"),
    ("You learned new words!", "en"),
    ("You read a story together!", "en"),
    ("You shared a story!", "en"),
    ("You told your story!", "en"),
    ("You said it out loud!", "en"),
    ("You did your shapes!", "en"),
    ("You named the shapes!", "en"),
    ("You made music!", "en"),
    ("You did your music!", "en"),
    ("You did your drawing!", "en"),
    ("You drew a picture!", "en"),
    ("You learned about good habits!", "en"),
    ("You practised a good habit!", "en"),
    ("You finished Monday!", "en"),
    ("You finished Tuesday!", "en"),
    ("You finished Wednesday!", "en"),
    ("You finished Thursday!", "en"),
    ("You finished Friday!", "en"),
    ("You finished Saturday!", "en"),
    ("You finished Sunday!", "en"),
    ("You did the whole week!", "en"),
    ("All done for today. Time to play!", "en"),
    ("You got to the end!", "en"),
]

# Lines the engine would read wrong as written, with a phoneme hint for the letter sound.
# The clip is stored under the pack's text.
SPOKEN = {
    "A. A says a. A for apple.": "A. A says [ah](/ˈæ/). A for apple.",
    "E. E says eh. E for elephant.": "E. E says [eh](/ˈɛ/). E for elephant.",
    "I. I says ih. I for igloo.": "I. I says [ih](/ˈɪ/). I for igloo.",
    "M. M says mmm. M for mango.": "M. M says [mmm](/mːː/). M for mango.",
    "S. S says sss. S for sun.": "S. S says [sss](/sːː/). S for sun.",
    "F. F says fff. F for fish.": "F. F says [fff](/fːː/). F for fish.",
    "L. L says lll. L for lion.": "L. L says [lll](/lːː/). L for lion.",
    "N. N says nnn. N for nose.": "N. N says [nnn](/nːː/). N for nose.",
    "R. R says rrr. R for rabbit.": "R. R says [rrr](/ɹːː/). R for rabbit.",
    "V. V says vvv. V for van.": "V. V says [vvv](/vːː/). V for van.",
    "Z. Z says zzz. Z for zip.": "Z. Z says [zzz](/zːː/). Z for zip.",
    # A lone "a" is read as the word a; these say the letter name.
    "Write your name, then a": "Write your name, then [a](/ˈA/)",
    "Write your name, then a and m": "Write your name, then [a](/ˈA/) and m",
    "Write your name, then a and e": "Write your name, then [a](/ˈA/) and e",
    "Write your name, then a, e and i": "Write your name, then [a](/ˈA/), e and i",
    "Write your name, then a, s and t": "Write your name, then [a](/ˈA/), s and t",
    "Open 'Letter sounds'. Say a, e and i.": "Open 'Letter sounds'. Say [a](/ˈA/), e and i.",
    "Write your name, then s and a": "Write your name, then s and [a](/ˈA/)",
    "Write your name, then m, s and a": "Write your name, then m, s and [a](/ˈA/)",
    "Write your name, then s, a and t": "Write your name, then s, [a](/ˈA/) and t",
    "Write a and t, then read 'at' together": "Write [a](/ˈA/) and t, then read 'at' together",
    "Sound it out: a": "Sound it out: [a](/ˈA/)",
    "Open 'Sound it out: a'. Listen to each word.": "Open 'Sound it out: [a](/ˈA/)'. Listen to each word.",
    "Open 'Sound it out: a'. Point and say each sound.": "Open 'Sound it out: [a](/ˈA/)'. Point and say each sound.",
    "Open 'Sound it out: a'. Find sat.": "Open 'Sound it out: [a](/ˈA/)'. Find sat.",
    "Open 'Sound it out: a'. Read cat and mat.": "Open 'Sound it out: [a](/ˈA/)'. Read cat and mat.",
    "Open 'Sound it out: a'. Read the cards to Papa.": "Open 'Sound it out: [a](/ˈA/)'. Read the cards to Papa.",
    "Open 'Sound it out: a'. Read your best three.": "Open 'Sound it out: [a](/ˈA/)'. Read your best three.",
    "Open 'a as in cat'. Say each word slowly.": "Open '[a](/ˈA/) as in cat'. Say each word slowly.",
    "Read 'a as in cat' and say each word": "Read '[a](/ˈA/) as in cat' and say each word",
    "a as in cat": "[a](/ˈA/) as in cat",
    "Write small letters a to z": "Write small letters [a](/ˈA/) to z",
    "A for apple": "[A](/ˈA/) for apple",
    "A for ant": "[A](/ˈA/) for ant",
    "A. Round like c, up, down.": "[A](/ˈA/). Round like c, up, down.",
    "Watch a": "Watch [a](/ˈA/)",
    "Open 'How to write it'. Make a big in the air.": "Open 'How to write it'. Make [a](/ˈA/) big in the air.",
    "Write a, e and i from memory, then cat": "Write [a](/ˈA/), e and i from memory, then cat",
    # Sound it out cards: each sound, then the word.
    "aaa... t. at.": "[aaa](/æːː/)... [t](/t/). at.",
    "sss... aaa... t. sat.": "[sss](/sːː/)... [aaa](/æːː/)... [t](/t/). sat.",
    "mmm... aaa... t. mat.": "[mmm](/mːː/)... [aaa](/æːː/)... [t](/t/). mat.",
    "c... aaa... t. cat.": "[c](/k/)... [aaa](/æːː/)... [t](/t/). cat.",
    "h... aaa... t. hat.": "[h](/h/)... [aaa](/æːː/)... [t](/t/). hat.",
    "mmm... aaa... p. map.": "[mmm](/mːː/)... [aaa](/æːː/)... [p](/p/). map.",
    "p... aaa... nnn. pan.": "[p](/p/)... [aaa](/æːː/)... [nnn](/nːː/). pan.",
    "t... aaa... p. tap.": "[t](/t/)... [aaa](/æːː/)... [p](/p/). tap.",
    "iii... t. it.": "[iii](/ɪːː/)... [t](/t/). it.",
    "sss... iii... t. sit.": "[sss](/sːː/)... [iii](/ɪːː/)... [t](/t/). sit.",
    "p... iii... nnn. pin.": "[p](/p/)... [iii](/ɪːː/)... [nnn](/nːː/). pin.",
    "t... iii... nnn. tin.": "[t](/t/)... [iii](/ɪːː/)... [nnn](/nːː/). tin.",
    "t... iii... p. tip.": "[t](/t/)... [iii](/ɪːː/)... [p](/p/). tip.",
    "p... iii... g. pig.": "[p](/p/)... [iii](/ɪːː/)... [g](/ɡ/). pig.",
    "d... iii... g. dig.": "[d](/d/)... [iii](/ɪːː/)... [g](/ɡ/). dig.",
    "b... iii... g. big.": "[b](/b/)... [iii](/ɪːː/)... [g](/ɡ/). big.",
    "d... ooo... g. dog.": "[d](/d/)... [ooo](/ɑːː/)... [g](/ɡ/). dog.",
    "p... ooo... t. pot.": "[p](/p/)... [ooo](/ɑːː/)... [t](/t/). pot.",
    "t... ooo... p. top.": "[t](/t/)... [ooo](/ɑːː/)... [p](/p/). top.",
    "h... ooo... p. hop.": "[h](/h/)... [ooo](/ɑːː/)... [p](/p/). hop.",
    "sss... uuu... nnn. sun.": "[sss](/sːː/)... [uuu](/ʌːː/)... [nnn](/nːː/). sun.",
    "b... uuu... sss. bus.": "[b](/b/)... [uuu](/ʌːː/)... [sss](/sːː/). bus.",
    "c... uuu... p. cup.": "[c](/k/)... [uuu](/ʌːː/)... [p](/p/). cup.",
    "b... uuu... g. bug.": "[b](/b/)... [uuu](/ʌːː/)... [g](/ɡ/). bug.",
    "h... eee... nnn. hen.": "[h](/h/)... [eee](/ɛːː/)... [nnn](/nːː/). hen.",
    "t... eee... nnn. ten.": "[t](/t/)... [eee](/ɛːː/)... [nnn](/nːː/). ten.",
    "p... eee... nnn. pen.": "[p](/p/)... [eee](/ɛːː/)... [nnn](/nːː/). pen.",
    "b... eee... d. bed.": "[b](/b/)... [eee](/ɛːː/)... [d](/d/). bed.",
}

# Lines whose clip failed the listening check; the phone voice says them.
NO_CLIP = {
    "Mango. Man, go. Clap 2 times!",
    "Rabbit. Rab, bit. Clap 2 times!",
    "Banana. Ba, na, na. Clap 3 times!",
    "Papaya. Pa, pa, ya. Clap 3 times!",
    "Butterfly. But, ter, fly. Clap 3 times!",
    "Watermelon. Wa, ter, mel, on. Clap 4 times!",
}


def normalise(text: str) -> str:
    return re.sub(r" {2,}", " ", unicodedata.normalize("NFC", text).strip())


def split_punct(token: str) -> tuple[str, str, str]:
    """Splits a token into leading punctuation, core and trailing punctuation."""
    start = 0
    while start < len(token) and unicodedata.category(token[start]).startswith("P"):
        start += 1
    end = len(token)
    while end > start and unicodedata.category(token[end - 1]).startswith("P"):
        end -= 1
    return token[:start], token[start:end], token[end:]


def apply_say_map(sentence: str, say: dict[str, str]) -> str:
    words = []
    for token in sentence.split(" "):
        lead, core, trail = split_punct(token)
        words.append(lead + say.get(core, core) + trail)
    return " ".join(words)


def word_count(text: str) -> int:
    return sum(1 for token in text.split(" ") if split_punct(token)[1])


def _lines(pack: dict, pack_language: str):
    """Yields (spoken text, language) for every hearable line, in walk order."""
    for sheet in pack.get("sheets", []):
        sheet_language = sheet.get("language", pack_language)
        for day in sheet["days"]:
            yield day["title"], sheet_language
            for task in day["tasks"]:
                yield task.get("say", task["text"]), task.get("language", sheet_language)
                if "cheer" in task:
                    yield task["cheer"], task.get("language", sheet_language)
        for task in sheet.get("everyDay", []):
            yield task.get("say", task["text"]), task.get("language", sheet_language)
            if "cheer" in task:
                yield task["cheer"], task.get("language", sheet_language)
        for key in ("intro", "restMessage", "weekGoal"):
            if key in sheet:
                yield sheet[key], sheet_language
        for habit in sheet.get("habits", []):
            yield habit.get("say", habit["text"]), sheet_language
    for award in pack.get("awards", []):
        yield award.get("say", award["label"]), award.get("language", pack_language)
    for milestone in pack.get("milestones", []):
        yield milestone["title"], pack_language
    for book in pack.get("wordbooks", []):
        book_language = book.get("language", pack_language)
        yield book["title"], book_language
        for card in book["cards"]:
            yield card.get("say", card["word"]), card.get("language", book_language)
    for story in pack.get("stories", []):
        story_language = story.get("language", pack_language)
        say = story.get("say", {})
        yield story["title"], story_language
        sentences = [apply_say_map(normalise(page["text"]), say) for page in story["pages"]]
        for sentence in sentences:
            yield sentence, story_language
        for sentence in sentences:
            for token in sentence.split(" "):
                yield split_punct(token)[1], story_language


def collect(packs: list[dict], language: str) -> list[str]:
    """Distinct normalised spoken texts in the given language, in first-seen order."""
    texts: dict[str, None] = {}
    for pack in packs:
        for text, line_language in _lines(pack, pack.get("language", "en-IN")):
            if line_language.split("-")[0].lower() != language:
                continue
            text = normalise(text)
            if text and text not in NO_CLIP:
                texts.setdefault(text)
    for text, phrase_language in APP_PHRASES:
        if phrase_language == language:
            texts.setdefault(normalise(text))
    return list(texts)


def clip_name(text: str) -> str:
    return "clips/" + hashlib.sha256(text.encode("utf-8")).hexdigest()[:10] + ".ogg"


def trim_silence(samples: np.ndarray, rate: int) -> np.ndarray:
    """Cuts quiet samples (under 0.01) from both ends, keeping 0.15 s on each side."""
    loud = np.flatnonzero(np.abs(samples) > 0.01)
    if loud.size == 0:
        return samples
    pad = int(0.15 * rate)
    return samples[max(loud[0] - pad, 0) : loud[-1] + pad + 1]


# Every zip entry gets this time, so the same clips make the same file.
ZIP_TIME = (1980, 1, 1, 0, 0, 0)


def write_entry(z: zipfile.ZipFile, name: str, data) -> None:
    info = zipfile.ZipInfo(name, date_time=ZIP_TIME)
    info.compress_type = zipfile.ZIP_DEFLATED
    z.writestr(info, data)


def old_clips(path: pathlib.Path, spoken: dict[str, str], settings: dict) -> dict[str, tuple[dict, bytes, str]]:
    """The clips of an earlier pack by text, with their bytes and the spoken form
    they were made from; none when the pack was made with other settings."""
    with zipfile.ZipFile(path) as z:
        meta = json.loads(z.read("voice.json"))
        changed = [key for key, value in settings.items() if meta.get(key) != value]
        if changed:
            print(f"{path} was made with another {', '.join(changed)}; rendering every line")
            return {}
        return {
            clip["text"]: (clip, z.read(clip["file"]), spoken.get(clip["text"], clip["text"]))
            for clip in meta["clips"]
        }


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="Render content pack lines into a .starbook-voice file.")
    ap.add_argument("--engine", required=True)
    ap.add_argument("--voice", required=True)
    ap.add_argument("--language", required=True)
    ap.add_argument("--speed", type=float, required=True)
    ap.add_argument("--id", required=True)
    ap.add_argument("--title", required=True)
    ap.add_argument("--credit", required=True)
    ap.add_argument("--packs", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--revision", type=int, default=1)
    ap.add_argument("--license", default="CC0-1.0")
    ap.add_argument("--from", dest="old", help="earlier pack whose unchanged clips are kept")
    ap.add_argument("--spoken", help="list of the spoken form each clip was made from, read and then written")
    args = ap.parse_args()
    if args.old and not args.spoken:
        sys.exit("--from needs --spoken")

    files = sorted(pathlib.Path(args.packs).glob("*.json"), key=lambda p: p.name)
    packs = [json.loads(f.read_text(encoding="utf-8")) for f in files]
    texts = collect(packs, args.language)

    names: dict[str, str] = {}
    for text in texts:
        name = clip_name(text)
        if name in names:
            sys.exit(f"clip name clash {name}: {names[name]!r} and {text!r}")
        names[name] = text

    kept = {}
    if args.old:
        spoken_path = pathlib.Path(args.spoken)
        if not spoken_path.exists():
            sys.exit(f"no spoken list at {spoken_path}")
        settings = {"engine": args.engine, "voice": args.voice, "language": args.language, "speed": args.speed}
        kept = old_clips(pathlib.Path(args.old), json.loads(spoken_path.read_text(encoding="utf-8")), settings)

    engine = None
    clips = []
    audio_files = []
    for n, text in enumerate(texts, 1):
        spoken = SPOKEN.get(text, text)
        if text in kept and kept[text][2] == spoken:
            old_clip, data, _ = kept[text]
            clip = {"text": text, "file": clip_name(text)}
            if "words" in old_clip:
                clip["words"] = old_clip["words"]
            clips.append(clip)
            audio_files.append(data)
            continue
        print(f"{n}/{len(texts)} {text}")
        engine = engine or importlib.import_module(f"engines.{args.engine}")
        samples, rate, timings = engine.render(spoken, args.voice, args.language, args.speed)
        buf = io.BytesIO()
        sf.write(buf, samples, rate, format="OGG", subtype="OPUS", compression_level=0.9)
        clip = {"text": text, "file": clip_name(text)}
        if timings is not None:
            if len(timings) == word_count(text):
                clip["words"] = [[round(s, 2), round(e, 2)] for s, e in timings]
            else:
                print(f"warning: word count differs, no words for {text!r}")
        clips.append(clip)
        audio_files.append(buf.getvalue())

    voice = {
        "starbookVoice": 1,
        "id": args.id,
        "revision": args.revision,
        "title": args.title,
        "language": args.language,
        "engine": args.engine,
        "voice": args.voice,
        "speed": args.speed,
        "license": args.license,
        "credit": args.credit,
        "clips": clips,
    }
    out = pathlib.Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for clip, data in zip(clips, audio_files):
            write_entry(z, clip["file"], data)
        write_entry(z, "voice.json", json.dumps(voice, ensure_ascii=False, indent=2))
    if args.spoken:
        made = {text: SPOKEN[text] for text in texts if text in SPOKEN}
        pathlib.Path(args.spoken).write_text(json.dumps(made, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
