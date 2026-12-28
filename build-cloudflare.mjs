import { readdir, mkdir, copyFile, readFile, writeFile, rm } from 'node:fs/promises';
import { extname } from 'node:path';

// Publish only web-facing root assets, never repository sources or config.
const extensions = new Set(['.html', '.js', '.css', '.jpg', '.jpeg', '.png', '.webp', '.svg', '.ico', '.mp4', '.webmanifest', '.json', '.txt', '.woff', '.woff2']);
const excluded = new Set(['package.json', 'package-lock.json', 'tsconfig.json', 'wrangler.json', 'wrangler.jsonc']);
await rm('pages-dist', { recursive: true, force: true });
await mkdir('pages-dist');
for (const entry of await readdir('.', { withFileTypes: true })) {
  if (!entry.isFile() || entry.name.startsWith('.') || excluded.has(entry.name)) continue;
  if (entry.name === '_redirects' || entry.name === '_headers' || extensions.has(extname(entry.name).toLowerCase())) {
    if (entry.name.endsWith('.html')) {
      const html = await readFile(entry.name, 'utf8');
      // Netlify's preview HUD does not exist on Pages; strip only its injected script tag.
      const cleaned = html.replace(/<script\b[^>]*\bsrc\s*=\s*["']\/\.netlify\/scripts\/hud[^"']*["'][^>]*>\s*<\/script\s*>/gi, '');
      await writeFile(`pages-dist/${entry.name}`, cleaned);
    } else {
      await copyFile(entry.name, `pages-dist/${entry.name}`);
    }
  }
}
console.log('Copied public web assets only.');
