"""Turn the packed data in data/*.b64 (gzip JSON) into ios/MyBible/Bibles/<id>.json.z (raw deflate JSON)
for the iPhone/iPad app, which reads them with NSData.decompressed(using: .zlib)."""
import base64, gzip, zlib
from pathlib import Path
root = Path(__file__).resolve().parent.parent
out = root / "ios/MyBible/Bibles"; out.mkdir(parents=True, exist_ok=True)
for n in ["kjv", "bsb", "web", "asv", "blb", "lex", "xref"]:
    raw = gzip.decompress(base64.b64decode((root / f"data/{n}.b64").read_text()))
    raw = raw.replace("\u00a0➔".encode(), b"")        # stray arrows the KJV came with
    raw = raw.replace(b"&#8212;;", "\u2014;".encode())       # Exodus 32:32
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    d = c.compress(raw) + c.flush()
    (out / f"{n}.json.z").write_bytes(d)
    print(f"{n}: {len(raw)/1e6:.1f} MB -> {len(d)/1e6:.1f} MB")
