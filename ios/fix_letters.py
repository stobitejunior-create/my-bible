"""Mend letters that were lost in some of the user's own Bible versions (a "\\ufffd" where a letter should be) and codes left
in the text. Works on ios/MyBible/Imported/x*.json.z in place; run it after import_versions.mjs. Prints counts only.

A lost letter is worked out from its place: before a final s, or at the end of a word, it was an apostrophe; between two
words, a hyphen; two together, a dash. The few names and French words are listed."""
import html, json, re, sys, zlib
from pathlib import Path

BAD = "\ufffd"
WORDS = {BAD + "neas": "Æneas", BAD + "non": "Ænon", "fianc" + BAD: "fiancé", "clich" + BAD: "cliché"}

def mend(v):
    if "&" in v:
        v = re.sub(r"&(#\d+|#x[0-9a-fA-F]+|quot|apos|amp|lt|gt|nbsp|mdash|ndash|rsquo|lsquo|ldquo|rdquo);", lambda m: html.unescape(m[0]), v).replace("\u2014;;", "\u2014;")
    if BAD not in v: return v
    for a, b in WORDS.items(): v = v.replace(a, b)
    v = v.replace(BAD * 2, "\u2014")
    v = re.sub(r"(?<=thereof)" + BAD + "(?=;)", "", v)                      # Isaiah 24:5
    v = re.sub(BAD + r"(?=[«»{}]*[sS]\b)", "’", v)                          # brother’s
    v = re.sub(r"(?<=[A-Za-z])" + BAD + r"(?=[A-Za-z])", "-", v)            # Beth-el
    return re.sub(r"(?<=[A-Za-z»}])" + BAD, "’", v)                         # fathers’

def load(p):
    return json.loads(zlib.decompress(p.read_bytes(), -15))

def main():
    for p in sorted((Path(__file__).resolve().parent / "MyBible/Imported").glob("x*.json.z")):
        old = load(p); new = [[[mend(v) for v in c] for c in b] for b in old]
        if new == old: continue
        n = sum(x != y for a, b in zip(old, new) for c, d in zip(a, b) for x, y in zip(c, d))
        left = sum(BAD in v for b in new for c in b for v in c)
        z = zlib.compressobj(9, zlib.DEFLATED, -15)
        p.write_bytes(z.compress(json.dumps(new, ensure_ascii=False, separators=(",", ":")).encode()) + z.flush())
        print(f"{p.name}: mended {n} verses, {left} still broken")

if __name__ == "__main__": main()
