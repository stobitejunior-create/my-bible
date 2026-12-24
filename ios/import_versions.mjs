// Converts Bible XML files (your own copies, for personal use) into the iPhone/iPad app's format:
// ios/MyBible/Imported/<id>.json.z (raw deflate JSON, [book][chapter][verse]) + Imported/versions.json.
// Red letters and God's words are carried over from the KJV, verse by verse (the same matcher as the Mac app).
// These files are copyrighted: ios/MyBible/Imported/ is in .gitignore and must never be committed or published.
// Usage: node ios/import_versions.mjs <folder with .xml files>
import fs from 'node:fs'; import path from 'node:path'; import zlib from 'node:zlib'; import { fileURLToPath } from 'node:url';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const src = process.argv[2]; if (!src) { console.error('usage: node ios/import_versions.mjs <folder>'); process.exit(1); }
const out = path.join(root, 'ios/MyBible/Imported'); fs.mkdirSync(out, { recursive: true });

// the red-letter matcher, taken from src/extras.js so the two never drift apart
const js = fs.readFileSync(path.join(root, 'src/extras.js'), 'utf8');
const grab = (start, end) => { const a = js.indexOf(start), b = js.indexOf(end, a); return js.slice(a, b); };
const code = grab('const ARCH=', 'async function addMarks');
const { markVerse } = new Function(code + '; return { markVerse };')();

const KJV = JSON.parse(zlib.gunzipSync(Buffer.from(fs.readFileSync(path.join(root, 'data/kjv.b64'), 'utf8'), 'base64')).toString());

const NAMES = { AMP: 'Amplified Bible', AMPC: 'Amplified Bible, Classic Edition', CEV: 'Contemporary English Version', ESV: 'English Standard Version', GNB: 'Good News Bible',
  GW: 'GOD’S WORD Translation', MSG: 'The Message', NASB: 'New American Standard Bible', NIV: 'New International Version', NKJV: 'New King James Version', NLT: 'New Living Translation',
  RSV: 'Revised Standard Version', RV: 'Revised Version', TLB: 'The Living Bible', TPT: 'The Passion Translation', TRC: 'Tyndale’s Bible' };
const ent = s => s.replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16))).replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(+d))
  .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
const clean = s => ent(s.replace(/<[^>]+>/g, '')).replace(/\s+/g, ' ').trim();

const list = [];
for (const f of fs.readdirSync(src).sort()) {
  const abbr = f.replace(/\.(xml|xmm)$/i, '').toUpperCase();
  if (abbr === 'KJV' || f.startsWith('.')) continue;          // the built-in KJV has Strong's numbers; keep that one
  let raw = fs.readFileSync(path.join(src, f));
  let text = /encoding="ISO-8859-1"/i.test(raw.slice(0, 200).toString('latin1')) ? raw.toString('latin1') : raw.toString('utf8');
  text = text.replace(/^﻿/, '');
  const data = Array.from({ length: 66 }, () => []);
  // three layouts: <b n><c n><v n>, <book number><chapter number><verse number>, Zefania <BIBLEBOOK bnumber><CHAPTER cnumber><VERS vnumber>
  const bookRe = /<(b|book|BIBLEBOOK)\b([^>]*)>([\s\S]*?)<\/\1>/g; let bm, order = 0;
  while ((bm = bookRe.exec(text))) {
    const num = (bm[2].match(/(?:number|bnumber)="(\d+)"/) || [])[1];
    const b = (num ? +num : order + 1) - 1; order++;
    if (b < 0 || b > 65) continue;
    const chRe = /<(c|chapter|CHAPTER)\b([^>]*)>([\s\S]*?)<\/\1>/g; let cm, corder = 0;
    while ((cm = chRe.exec(bm[3]))) {
      const c = +((cm[2].match(/(?:n|number|cnumber)="(\d+)"/) || [])[1] || corder + 1) - 1; corder++;
      const vs = data[b][c] = data[b][c] || [];
      const vRe = /<(v|verse|VERS)\b([^>]*)>([\s\S]*?)<\/\1>/g; let vm, vorder = 0;
      while ((vm = vRe.exec(cm[3]))) {
        const v = +((vm[2].match(/(?:n|number|vnumber)="(\d+)"/) || [])[1] || vorder + 1) - 1; vorder++;
        vs[v] = clean(vm[3]);
      }
    }
  }
  let verses = 0, marked = 0;
  for (let b = 0; b < 66; b++) { const B = data[b];
    for (let c = 0; c < B.length; c++) { B[c] = Array.from(B[c] || [], x => x || '');
      for (let v = 0; v < B[c].length; v++) { if (!B[c][v]) continue; verses++;
        const k = KJV[b] && KJV[b][c] && KJV[b][c][v]; const r = k && markVerse(B[c][v], k); if (r) { B[c][v] = r; marked++; } } }
    for (let c = 0; c < B.length; c++) if (!B[c]) B[c] = []; }
  if (verses < 1000) { console.log(`${f}: skipped (only ${verses} verses found)`); continue; }
  const id = 'x' + abbr.toLowerCase();
  fs.writeFileSync(path.join(out, id + '.json.z'), zlib.deflateRawSync(Buffer.from(JSON.stringify(data)), { level: 9 }));
  list.push({ id, abbr, name: NAMES[abbr] || abbr, marked: marked > 0 });
  console.log(`${abbr}: ${verses} verses, red letters in ${marked}`);
}
fs.writeFileSync(path.join(out, 'versions.json'), JSON.stringify(list));
console.log('Now run: python3 ios/fix_letters.py   (mends lost apostrophes and hyphens)');
