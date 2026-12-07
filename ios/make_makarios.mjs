// Makes ios/MyBible/Imported/makarios.json for the iPhone/iPad app's Shuffle: Ben's Dag Heward-Mills list (src/makarios.js)
// joined to the chapter titles the Mac app read from his own EPUBs, matched the same way as the Mac app (src/extras.js).
// Output stays in the git-ignored Imported/ folder: it is made from his own books and is never published.
//   [{t: title, n: chapters, s: makarios|mini|school, f: EPUB file name, ch: [[chapter title, "path#anchor"], …]}]
import fs from 'fs'; import os from 'os'; import path from 'path';
const root = path.join(import.meta.dirname, '..'), read = f => fs.readFileSync(path.join(root, f), 'utf8');
const ex = read('src/extras.js'), part = (a, b) => ex.slice(ex.indexOf(a), ex.indexOf(b));
const mac = new Function(read('src/makarios.js') + part('let EPIDX=null', 'async function epubIndex') + part('const EP_ALIAS', 'function epReadHTML') +
  ';return {MAKARIOS,epKey,epChapters,epFor,EP_NUM,use:m=>{EPMAP=m}}')();
const idx = path.join(os.homedir(), 'Library/Application Support/My Bible/epub-index.json');
const books = fs.existsSync(idx) ? JSON.parse(fs.readFileSync(idx)) : [];
const map = new Map();
for (const e of books) { e.ch = mac.epChapters(e); const k = mac.epKey(e.title), cur = map.get(k); if (!cur || e.ch.length > cur.ch.length) map.set(k, e); }
mac.use(map);
const clean = t => t.replace(mac.EP_NUM, '').replace(/^[\s:.\-–]+/, '') || t;
const out = mac.MAKARIOS.map(([t, n, s]) => {
  const e = mac.epFor(t), o = { t, n: n || 0, s };
  if (e) { o.f = path.basename(e.file); o.et = e.title; if (n && e.ch.length >= n) o.ch = e.ch.slice(0, n).map(c => [clean(c[0]), c[1]]); }
  return o;
});
const dir = path.join(root, 'ios/MyBible/Imported'); fs.mkdirSync(dir, { recursive: true });
fs.writeFileSync(path.join(dir, 'makarios.json'), JSON.stringify(out));
console.log(`${out.length} books, ${out.filter(o => o.f).length} with a file, ${out.filter(o => o.ch).length} with chapter titles`);
