#!/usr/bin/env python3
"""Compares transcripts with the known text and checks the subtitles. Prints numbers, never text.
Usage: score.py <folder with *.ref.json> <folder with *.json and *.srt>"""
import glob, json, os, re, sys


def words(text):
    text = re.sub(r"[\[\(][^\]\)]*[\]\)]|>>", " ", text.lower().replace("ß", "ss"))
    return re.findall(r"[a-zäöü0-9]+", text)


def align(ref, hyp):
    n, m = len(ref), len(hyp)
    d = [list(range(m + 1))] + [[i] + [0] * m for i in range(1, n + 1)]
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]))
    hit, i, j = [False] * n, n, m
    while i and j:
        if d[i][j] == d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]):
            hit[i - 1] = ref[i - 1] == hyp[j - 1]
            i, j = i - 1, j - 1
        elif d[i][j] == d[i - 1][j] + 1:
            i -= 1
        else:
            j -= 1
    return d[n][m], hit


def seconds(stamp):
    h, m, rest = stamp.split(":")
    s, ms = rest.split(",")
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000


def lint(path):
    if not os.path.exists(path):
        return "-", "-"
    cards = []
    for block in open(path, encoding="utf-8").read().strip().split("\n\n"):
        lines = block.split("\n")
        m = re.match(r"(\S+) --> (\S+)", lines[1]) if len(lines) > 1 else None
        if m:
            cards.append((seconds(m[1]), seconds(m[2]), lines[2:]))
    overlaps = sum(a[1] > b[0] + 1e-6 for a, b in zip(cards, cards[1:]))
    return overlaps, sum(len(line) > 42 for c in cards for line in c[2])


def main():
    refs, out = sys.argv[1:3]
    print(f"{'file':12s} {'WER':>7s} {'lost':>8s} {'words':>11s} {'overlaps':>9s} {'long lines':>11s}")
    for path in sorted(glob.glob(os.path.join(out, "*.json"))):
        name = os.path.basename(path)[:-5]
        hyp = words(" ".join(s["text"] for s in json.load(open(path, encoding="utf-8"))))
        overlaps, long_lines = lint(os.path.join(out, name + ".srt"))
        ref_path = os.path.join(refs, name + ".ref.json")
        if not os.path.exists(ref_path):
            print(f"{name[-12:]:12s} {'-':>7s} {'-':>8s} {len(hyp):>11d} {overlaps!s:>9s} {long_lines!s:>11s}")
            continue
        ref, flat, owner = json.load(open(ref_path, encoding="utf-8")), [], []
        for k, sentence in enumerate(ref):
            w = words(sentence["text"])
            flat += w
            owner += [k] * len(w)
        distance, hit = align(flat, hyp)
        lost = sum(sum(h for h, o in zip(hit, owner) if o == k) < 0.3 * owner.count(k) for k in range(len(ref)))
        print(f"{name:12s} {100 * distance / len(flat):6.1f}% {lost:>4d}/{len(ref):<3d} {len(hyp):>5d}/{len(flat):<5d} {overlaps!s:>9s} {long_lines!s:>11s}")


main()
