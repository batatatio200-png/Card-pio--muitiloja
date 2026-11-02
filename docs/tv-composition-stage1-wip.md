# TV composition editor — implementation stage 1 (WIP)

**Status:** interactive local laboratory and pure layout core; not integrated with the store ADM, licensed terminal player, or Supabase. Do not merge as production-ready. No database migration was applied and no store/terminal configuration was changed.

## What exists in this PR

- `tv-composition-lab.html` is a functional, isolated editor backed by fictional fixture stores and catalog/media content. It supports adding catalog, media, clock, and text modules; move/resize with pointer/touch; percentage dimensions/positions; aspect-ratio lock for images; portrait/landscape preview; independent local save per fictional store and screen; and clear per-screen reset.
- The future `Quero contratar` CTA is disabled without a link.
- `tv-composition-core.js` validates/normalizes layouts and scopes lab storage keys to allowlisted fictional IDs.
- A node:test suite covers edge clamping, locked media ratio on landscape and portrait canvases, store/screen storage isolation, empty fallback for absent config, and rejects non-demo IDs / duplicate module IDs.
- `supabase/migrations/061_tv_screen_composition_layout.sql` is a **draft only** for one row per screen with isolated RLS. It has not been applied to either project.

## Audit basis

Main was verified at `70be6e65782683edb92065511557e50c3cdf93a0`. PRs #39 and #42 are open WIP; #39 is a local template visual and #42 is an audit note, not a composition feature. Read-only project inspection confirmed a separate test/lab project `svjrwqwtrkmvkvofbera` with `customer_tv_screens`, existing per-screen licensing, and `customer_can_manage_tv_screen(uuid)` / `customer_tv_screen_is_public(uuid)` functions. The production project is `ghwzufzxshigdglyqksj`; no writes were made to either. Existing `tv-screen.html` loads content by store slug / optional licensed screen slug, schedules playlists/cards, clock/weather/alerts, and has existing player timing and pairing behavior; this PR does not replace those paths.

## Why server integration is still a follow-up

A safe durable implementation must update the ADM to enumerate a user's licensed screens, load/save only the selected `screen_id`, add explicit transaction/save/error UX and validate server JSON, and update both existing screen render paths in the TV player without changing playlist timing, store settings, weather, audio, alerts, license, or pairing code. This PR deliberately does not fake durable persistence with localStorage or route arbitrary layout data into production. The SQL is staged for review only; an integration PR must test policies and migration on an isolated database branch/fixture first. Real store/device tests require explicit approval after that isolated end-to-end setup.

## Test instructions

With Node.js available, run `node --test scratch/tv-composition-core.test.js` or copy the three project files into a temporary site root and open `tv-composition-lab.html`. Use only the two clearly fictional fixture stores and two fixture screens. Browser localStorage never synchronizes between browsers/devices and must not be treated as server persistence. The Netlify deploy preview is not public unless explicitly changed; inspect its protection before any manual browser test.
