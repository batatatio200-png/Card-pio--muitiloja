import { readdir, mkdir, copyFile, rm } from 'node:fs/promises';
import { extname } from 'node:path';

// Publish only web-facing root assets, never repository sources or config.
const extensions = new Set(['.html', '.js', '.css', '.jpg', '.jpeg', '.png', '.webp', '.svg', '.ico', '.mp4', '.webmanifest', '.json', '.txt', '.woff', '.woff2']);
const excluded = new Set(['package.json', 'package-lock.json', 'tsconfig.json', 'wrangler.json', 'wrangler.jsonc']);
await rm('pages-dist', { recursive: true, force: true });
await mkdir('pages-dist');
for (const entry of await readdir('.', { withFileTypes: true })) {
  if (!entry.isFile() || entry.name.startsWith('.') || excluded.has(entry.name)) continue;
  if (entry.name === '_redirects' || entry.name === '_headers' || extensions.has(extname(entry.name).toLowerCase())) {
    await copyFile(entry.name, `pages-dist/${entry.name}`);
  }
}
console.log('Copied public web assets only.');
