"""Thayer's Greek and Brown-Driver-Briggs Hebrew definitions (short forms), part of speech and how to say the word, for the
Strong's page: ios/MyBible/Imported/defs.json.z. Kept out of git like the other Imported files.
Usage: python3 ios/make_defs.py BDBT.json     (from https://bolls.life/static/dictionaries/BDBT.zip)
Out: { "G25": [part of speech, pronunciation, Strong's origin (Greek only), [[level, "1.", text], …]] }
In the texts, ⟦G5368⟧ is another Strong's number and ⟦43.7.45|Ac. 7:45⟧ a verse (book from 0, chapter and verse from 1)."""
import html, json, re, sys, zlib
from pathlib import Path

def text(s):
    s = re.sub(r"<a [^>]*href=[\"']?S:([HG])0*(\d+)[^>]*>.*?</a>", r"⟦\1\2⟧", s)
    s = re.sub(r"<a [^>]*href=[\"']?[^>]*?/(\d+)/(\d+)/(\d+)[^>]*>(.*?)</a>", lambda m: f"⟦{int(m[1])-1}.{m[2]}.{m[3]}|{m[4]}⟧" if 1 <= int(m[1]) <= 66 else m[4], s)
    s = html.unescape(re.sub(r"<[^>]*>", "", s))
    return re.sub(r"\s+", " ", s).replace(" ,", ",").strip()

def greek(d):
    body = re.search(r'- Definition:(.*?)<p class="origin"', d, re.S)
    if not body: return []
    out = []
    for cls, t in re.findall(r"<p(?: class='li(\d+)')?>(.*?)(?=<p[ >]|$)", "<p>" + body[1], re.S):
        m = re.match(r"\s*<b>(\w+\.)</b>(.*)", t, re.S)
        mark, t = (m[1], text(m[2])) if m else ("", text(t))
        if t: out.append([int(cls) // 260 - 1 if cls else 0, mark, t])
    return out

def hebrew(d):
    body = re.search(r"BDB Definition</b>:</p>(.*?)<p />\s*Origin:", d, re.S)
    if not body: return []
    out, stack, cur = [], [], None
    for t in re.split(r"(<ol[^>]*>|</ol>|<li>|</li>)", body[1]):
        if t.startswith("<ol"): stack.append(["a" in t[3:], 0]); cur = None
        elif t == "</ol>": stack and stack.pop(); cur = None
        elif t == "<li>":
            if not stack: stack.append([False, 0])
            stack[-1][1] += 1; n = stack[-1][1]
            cur = (chr(96 + n) if stack[-1][0] and n < 27 else str(n)) + "."
        elif t != "</li>" and (x := text(t)): out.append([max(0, len(stack) - 1), cur or "", x]); cur = None
    return out

out = {}
for x in json.loads(Path(sys.argv[1]).read_text()):
    k, d = re.sub(r"^([HG])0*", r"\1", x["topic"]), x["definition"]
    pos = re.search(r"Part\(s\) of speech:(.*?)(?:<p />|$)", d, re.S)
    st = re.search(r"- Strong'?s:(.*)$", d, re.S); origin = ""
    if st and k[0] == "G":
        s, depth = text(st[1]), 0
        for i, ch in enumerate(s):
            depth += ch in "([" ; depth -= ch in ")]"
            if ch == ";" and depth <= 0: origin = s[:i].replace("[⟦", "⟦").replace("⟧]", "⟧").replace("hebrew", "Hebrew"); break
    out[k] = [text(pos[1]) if pos else "", (x.get("pronunciation") or "").strip(), origin, greek(d) if k[0] == "G" else hebrew(d)]
raw = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode()
c = zlib.compressobj(9, zlib.DEFLATED, -15)
p = Path(__file__).resolve().parent / "MyBible/Imported/defs.json.z"; p.write_bytes(c.compress(raw) + c.flush())
print(len(out), "entries,", sum(not v[3] for v in out.values()), "without a definition,", sum(not v[0] for v in out.values()), "without a part of speech,", p.stat().st_size // 1024, "KB")
if len(sys.argv) > 2:
    for k in sys.argv[2:]: print(k, *out[k][:3], *[f"\n  {'   ' * l}{m} {t}" for l, m, t in out[k][3]])
