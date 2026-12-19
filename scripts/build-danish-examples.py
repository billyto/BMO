#!/usr/bin/env python3
"""Builds Sources/BMOLib/Resources/danish-examples.json, the offline table of
Danish example sentences with English translations that Sig adds to Danki
cards.

Source: Tatoeba (https://tatoeba.org), sentences and translations by its
contributors, CC BY 2.0 FR (some sentences CC0). Credited in the README and
in the table itself; each row keeps its Tatoeba sentence id.

    scripts/build-danish-examples.py              # downloads the exports
    scripts/build-danish-examples.py path/to/dir  # dir with the three .tsv files

Keeps Danish sentences of 3 to 12 words that have an English translation,
each with the first linked English sentence.

Output shape: {"_source": "...", "sentences": [[tatoebaID, danish, english], ...]}
"""

import bz2
import json
import os
import re
import sys
import tempfile
import urllib.request

BASE = "https://downloads.tatoeba.org/exports/per_language/"
FILES = ["dan/dan_sentences.tsv.bz2", "dan/dan-eng_links.tsv.bz2", "eng/eng_sentences.tsv.bz2"]
OUT = os.path.join(os.path.dirname(__file__), "..", "Sources", "BMOLib", "Resources", "danish-examples.json")
SOURCE = ("Danish example sentences and English translations from Tatoeba (https://tatoeba.org), "
          "by its contributors, licensed CC BY 2.0 FR (https://creativecommons.org/licenses/by/2.0/fr/). "
          "The first number in each row is the Danish sentence's Tatoeba id: https://tatoeba.org/sentences/show/<id>")

MIN_WORDS, MAX_WORDS = 3, 12


def words(text):
    return re.findall(r"\w+", text.lower())


def read_tsv(directory, name):
    plain = os.path.join(directory, name)
    if os.path.exists(plain):
        return open(plain, encoding="utf-8")
    return bz2.open(plain + ".bz2", "rt", encoding="utf-8")


def download(directory):
    for path in FILES:
        target = os.path.join(directory, os.path.basename(path))
        print(f"Downloading {BASE + path}…")
        request = urllib.request.Request(BASE + path, headers={"User-Agent": "Sig build script"})
        with urllib.request.urlopen(request) as response, open(target, "wb") as out:
            out.write(response.read())


def build(directory):
    danish = {}
    for line in read_tsv(directory, "dan_sentences.tsv"):
        sentence_id, _, text = line.rstrip("\n").split("\t", 2)
        danish[sentence_id] = text.strip()

    links = {}
    for line in read_tsv(directory, "dan-eng_links.tsv"):
        danish_id, english_id = line.split()[:2]
        links.setdefault(danish_id, []).append(english_id)

    wanted = {e for ids in links.values() for e in ids}
    english = {}
    for line in read_tsv(directory, "eng_sentences.tsv"):
        sentence_id, _, text = line.rstrip("\n").split("\t", 2)
        if sentence_id in wanted:
            english[sentence_id] = text.strip()

    rows = []
    for sentence_id, text in danish.items():
        translation = next((english[e] for e in links.get(sentence_id, []) if e in english), None)
        if translation and MIN_WORDS <= len(words(text)) <= MAX_WORDS:
            rows.append([int(sentence_id), text, translation])
    rows.sort()
    return rows


def main():
    if len(sys.argv) > 1:
        directory = sys.argv[1]
    else:
        directory = tempfile.mkdtemp()
        download(directory)
    rows = build(directory)
    with open(OUT, "w", encoding="utf-8") as out:
        json.dump({"_source": SOURCE, "sentences": rows}, out, ensure_ascii=False, separators=(",", ":"))
        out.write("\n")
    print(f"Wrote {len(rows)} sentences to {os.path.normpath(OUT)} ({os.path.getsize(OUT):,} bytes)")


if __name__ == "__main__":
    main()
