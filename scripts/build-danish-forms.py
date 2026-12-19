#!/usr/bin/env python3
"""Builds Sources/BMOLib/Resources/danish-forms.json, the offline table of
Danish noun genders and inflected forms that Sig adds to Danki cards.

Source: Kaikki.org's machine-readable extract of English Wiktionary's Danish
entries (https://kaikki.org/dictionary/Danish/), CC BY-SA 4.0. Wiktionary
contributors are credited in the README and in the table itself.

    scripts/build-danish-forms.py                      # downloads the extract
    scripts/build-danish-forms.py path/to/file.jsonl.gz

Only keys Danki's card format names are written (docs/card-format.md in the
Danki repo): nouns `gender`, `definite`, `plural`, `definitePlural`; verbs
`present`, `past`, `perfect`; adjectives `neuter`, `plural`. A verb whose
entry has no perfect gets none: guessing "har" would be wrong for verbs that
take "er".

Output shape: {"_source": "...", "words": {word: {wordClass: {key: form}}}},
with word classes named as in Sig's `WordClass` (noun, verb, adjective).
When Wiktionary has two entries of the same class for a word, the first wins.
"""

import gzip
import json
import os
import sys
import tempfile
import urllib.request

URL = "https://kaikki.org/dictionary/Danish/kaikki.org-dictionary-Danish.jsonl.gz"
OUT = os.path.join(os.path.dirname(__file__), "..", "Sources", "BMOLib", "Resources", "danish-forms.json")
SOURCE = ("Danish genders and word forms from English Wiktionary (https://en.wiktionary.org), "
          "by its contributors, licensed CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/), "
          "via Kaikki.org (https://kaikki.org)")

POS = {"noun": "noun", "verb": "verb", "adj": "adjective"}


def clean(form):
    """A usable form, or None for placeholders and annotated values. Forms
    under three letters are parser leftovers, like the gender marker "c"
    filed as a definite singular."""
    if not form:
        return None
    form = form.strip()
    if len(form) < 3 or not form[0].isalpha() or any(c in form for c in "()/,;~"):
        return None
    return form


def pick(forms, need, avoid=(), accept=lambda form: True):
    """The first form with all of `need`'s tags and none of `avoid`'s that
    passes `clean` and `accept`."""
    for f in forms:
        tags = set(f.get("tags", []))
        if need <= tags and not tags & set(avoid):
            value = clean(f.get("form"))
            if value and accept(value):
                return value
    return None


# A plural can change the first vowel: and → ænder.
MUTATED = {"a": "æ", "å": "æ", "o": "ø", "u": "y"}


def same_start(word, form):
    """Whether a noun form starts like its word. Compounds whose entry only
    inflects the last part ("elcykel" → "cykler") fail this and are dropped."""
    w, f = word[:1].lower(), form[:1].lower()
    return f == w or f == MUTATED.get(w)


def noun_gender(entry):
    # Head expansions read "hund c (singular definite hunden, …)": c is
    # common gender (en), n is neuter (et).
    for head in entry.get("head_templates", []):
        parts = head.get("expansion", "").split(" ")
        if len(parts) > 1 and parts[1] in ("c", "n"):
            return "en" if parts[1] == "c" else "et"
    return None


def inflection(entry, word_class):
    forms = entry.get("forms", [])
    word = entry["word"]
    if word_class == "noun":
        # A definite form adds an ending, so it's never shorter than the word;
        # a shorter one is a mis-parse.
        definite = lambda form: len(form) >= len(word) and same_start(word, form)
        result = {
            "gender": noun_gender(entry),
            "definite": pick(forms, {"definite", "singular"}, ("genitive",), definite),
            "plural": pick(forms, {"indefinite", "plural"}, ("genitive",), lambda form: same_start(word, form)),
            "definitePlural": pick(forms, {"definite", "plural", "nominative"}, accept=definite),
        }
    elif word_class == "verb":
        result = {
            "present": pick(forms, {"present"}, ("passive",)),
            "past": pick(forms, {"past"}, ("passive", "participle")),
            # Only with its auxiliary: a bare participle doesn't say har or er.
            "perfect": pick(forms, {"perfect"}, accept=lambda form: form.startswith(("har ", "er "))),
        }
    else:
        result = {
            "neuter": pick(forms, {"neuter"}),
            "plural": pick(forms, {"plural"}, ("comparative", "superlative")),
        }
    return {k: v for k, v in result.items() if v}


def build(path):
    words = {}
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            entry = json.loads(line)
            word_class = POS.get(entry.get("pos"))
            word = entry.get("word", "")
            if not word_class or not word or " " in word:
                continue
            classes = words.setdefault(word, {})
            if word_class in classes:
                continue  # first entry of a class wins
            found = inflection(entry, word_class)
            if found:
                classes[word_class] = found
    return {w: c for w, c in sorted(words.items()) if c}


def main():
    if len(sys.argv) > 1:
        path = sys.argv[1]
    else:
        path = os.path.join(tempfile.mkdtemp(), "danish.jsonl.gz")
        print(f"Downloading {URL}…")
        request = urllib.request.Request(URL, headers={"User-Agent": "Sig build script"})
        with urllib.request.urlopen(request) as response, open(path, "wb") as out:
            out.write(response.read())
    words = build(path)
    with open(OUT, "w", encoding="utf-8") as out:
        json.dump({"_source": SOURCE, "words": words}, out, ensure_ascii=False,
                  separators=(",", ":"), sort_keys=True)
        out.write("\n")
    print(f"Wrote {len(words)} words to {os.path.normpath(OUT)} ({os.path.getsize(OUT):,} bytes)")


if __name__ == "__main__":
    main()
