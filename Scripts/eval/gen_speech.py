#!/usr/bin/env python3
"""Makes synthetic meeting audio with macOS voices. The text is known and nothing is private.
Usage: gen_speech.py <output folder>     Needs ffmpeg."""
import array, json, os, random, subprocess, sys, wave

RATE = 16000
EN = """Let us start with the status of the search index and the nightly import.
I think the desktop build is green but the packaging job still fails on the signing step.
Can you share your screen and show us the chart on the second page?
We agreed last week that the release candidate goes out on Wednesday afternoon.
The reviewer asked for two more unit tests before we merge the pull request.
My suggestion is to keep the old endpoint alive for one more sprint.
Sorry, I was on mute, could you repeat the last question please?
The backend team will rotate the certificates over the weekend.
We lost about thirty percent of the events because the queue was full.
Please write down the action items so nobody forgets them.
I would rather fix the root cause than add another retry.
The customer reported that the login screen freezes after the update.
Does anybody know who owns the deployment script these days?
It looks like the cache is invalidated every time the app goes to the background.
Let me check the logs and come back to you in ten minutes.
The design team moved the settings button to the top right corner.
We should not block the release because of a cosmetic issue.
There is a memory leak in the audio session when the headset disconnects.
How many people are going to join the workshop in December?
I will write a short summary and send it to the whole group.
Honestly, the documentation is outdated and confusing for new colleagues.
The numbers from last month look much better than we expected.
If we change the schema now, we have to migrate all the devices again.
Could you please send me the link to the dashboard after this call?
That is a good point, but I am not sure we have the budget for it.
The test environment was down for almost two hours this morning.
We need a decision about the new analytics provider before the end of the week.
Let us take that discussion offline and continue with the next topic.
I tried to reproduce the crash yesterday but it only happens on older phones.
Thank you everyone, I think we covered all the important points today.""".split("\n")
DE = """Guten Morgen zusammen, fangen wir mit dem Stand der Aufgaben an.
Ich habe gestern die Rechnung geprüft und eine falsche Adresse gefunden.
Kannst du bitte kurz deinen Bildschirm teilen?
Die neue Version geht am Mittwoch an die Tester raus.
Wir müssen noch zwei Aufgaben in diesem Sprint abschließen.
Das Meeting mit dem Kunden wurde auf nächste Woche verschoben.
Möchtest du einen Ausdruck oder reicht dir eine Datei?
Der Server war heute Morgen fast zwei Stunden nicht erreichbar.
Ich finde, wir sollten zuerst die Ursache beheben.
Wer kümmert sich um die Dokumentation für die neuen Kollegen?
Die Zahlen vom letzten Monat sind deutlich besser als erwartet.
Lass uns das später in einer kleineren Runde besprechen.
Ich schreibe die offenen Punkte auf und schicke sie euch heute Nachmittag.
Hast du die Rückmeldung schon gelesen und beantwortet?
Ohne die Freigabe vom Datenschutz können wir das nicht veröffentlichen.
Vielen Dank, dann sehen wir uns morgen wieder.""".split("\n")
VOICES = {"en": ["Samantha", "Daniel", "Karen", "Moira", "Tessa", "Rishi"],
          "de": ["Anna (German (Germany))", "Eddy (German (Germany))", "Flo (German (Germany))", "Reed (German (Germany))"]}
FAR = ("anoisesrc=color=pink:amplitude=0.02:sample_rate=16000:seed=7[n];"
       "[0:a]volume=-22dB,aecho=0.8:0.7:35|70|120:0.45|0.3|0.2,lowpass=f=3400[v];"
       "[v][n]amix=inputs=2:duration=first:normalize=0")


def speak(text, voice, folder):
    path = os.path.join(folder, "tmp.wav")
    subprocess.run(["say", "-v", voice, "-o", path, "--data-format=LEI16@16000", text], check=True)
    with wave.open(path) as w:
        samples = array.array("h")
        samples.frombytes(w.readframes(w.getnframes()))
    os.remove(path)
    return samples


def build(folder, name, items, pause, rng):
    out, ref = array.array("h", [0] * RATE), []
    for text, language in items:
        samples = speak(text, rng.choice(VOICES[language]), folder)
        start = len(out) / RATE
        out.extend(samples)
        ref.append({"start": round(start, 2), "end": round(len(out) / RATE, 2), "lang": language, "text": text})
        out.extend([0] * int(RATE * rng.uniform(*pause)))
    clean = os.path.join(folder, name + ".wav")
    with wave.open(clean, "wb") as w:
        w.setnchannels(1), w.setsampwidth(2), w.setframerate(RATE), w.writeframes(out.tobytes())
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", clean, "-filter_complex", FAR, "-ar", "16000", "-ac", "1",
                    os.path.join(folder, name + "_far.wav")], check=True)
    for variant in (name, name + "_far"):
        with open(os.path.join(folder, variant + ".ref.json"), "w", encoding="utf-8") as f:
            json.dump(ref, f, ensure_ascii=False)
    print(f"{name}: {len(out) // RATE} s, {len(ref)} sentences")


def main():
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    rng = random.Random(7)
    en, de = [(t, "en") for t in EN], [(t, "de") for t in DE]
    build(folder, "en", en, (0.2, 0.9), rng)
    build(folder, "de", de, (0.2, 0.9), rng)
    mixed = en + de
    rng.shuffle(mixed)
    build(folder, "mix", mixed, (0.1, 1.2), rng)


main()
