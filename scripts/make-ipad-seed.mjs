import fs from 'node:fs';
import path from 'node:path';

const ROOT = '/Users/liaosong/Fintech-Library';
const SEED = path.join(ROOT, 'ipad-app/Sources/Seed');
fs.mkdirSync(path.join(SEED, 'pdfs'), { recursive: true });
fs.mkdirSync(path.join(SEED, 'cache'), { recursive: true });

const lib = JSON.parse(fs.readFileSync(path.join(ROOT, 'library-app/library-data.json'), 'utf8'));
for (const id of lib.order) {
  fs.copyFileSync(path.join(ROOT, id), path.join(SEED, 'pdfs', id));
}
fs.writeFileSync(path.join(SEED, 'seed.json'), JSON.stringify({ order: lib.order, docs: lib.docs }));

const cacheDir = path.join(ROOT, 'library-app/ai-cache');
const aiSeeds = [];
for (const f of fs.readdirSync(cacheDir)) {
  if (!f.endsWith('.json')) continue;
  const id = f.slice(0, -5);
  fs.copyFileSync(path.join(cacheDir, id + '.html'), path.join(SEED, 'cache', id + '.html'));
  fs.copyFileSync(path.join(cacheDir, f), path.join(SEED, 'cache', f));
  const figSrc = path.join(cacheDir, 'figs', id);
  if (fs.existsSync(figSrc)) {
    const dst = path.join(SEED, 'figs', id);
    fs.mkdirSync(dst, { recursive: true });
    for (const g of fs.readdirSync(figSrc)) fs.copyFileSync(path.join(figSrc, g), path.join(dst, g));
  }
  aiSeeds.push(id);
}
fs.cpSync(path.join(ROOT, 'library-app/public/vendor/katex'), path.join(SEED, 'katex'), { recursive: true });
console.log(JSON.stringify({ docs: lib.order.length, aiSeeds }));