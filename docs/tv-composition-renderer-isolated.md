# Isolated TV composition renderer (not integrated)

This PR adds `tv-composition-renderer.js` as a reusable, standalone renderer plus `tv-composition-renderer-fixture.html` for fictional fixture scenarios. It intentionally does **not** change `tv-screen.html`, the Android player, Supabase schemas/RPCs, pairing, ADM, production playlists, or orders. Nothing fetches data or persists layouts. The published composition editor remains a demo and this renderer is not wired into it or the real player.

## Renderer contract

```js
const renderHandle = TVCompositionRenderer.render(container, {
  layout,            // already obtained/authorized layout object; renderer validates bounds
  data,              // trusted API adapter supplies store-scoped data; renderer does not fetch
  enabled: true,     // false or missing/invalid layout => safe fallback
  assetHosts: [],    // explicit trusted HTTPS asset-host allowlist
  videoHosts: [],    // explicit trusted HTTPS media-provider-host allowlist
  queueEnabled: false, // must be explicitly true for the optional queue
  locale: 'pt-BR'
});
// On layout change, terminal/store switch, player exit, or teardown:
renderHandle.destroy();
```

The allowed module types are `catalog`, `image`, `video`, `clock`, `text`, and optional `queue`. Module IDs and numeric bounds are validated; invalid layouts fail closed to fallback. Text uses `textContent`; no HTML injection, arbitrary links, or remote data access. Images require a caller-supplied host allowlist and HTTPS. Video providers are restricted by an explicit caller allowlist; YouTube/Vimeo embeds are normalized to provider embed URLs, media files require supported extensions, and playback begins muted. The visible sound button requires a user action; autoplay behavior is still browser/device dependent. Queue rendering is opt-in and accepts only the caller-provided queue fields; actual privacy, filtering, authorization, and status transitions belong in a reviewed API adapter/backend, not this renderer.

## Fixture

Open the fixture page from a private preview or local static server. The page's menu, queue, image and video examples are fictional; its media hosts use the reserved `.test` domain and do not resolve. Fixture layout variants cover landscape and portrait, bad bounds/fallback, module removal, store-input replacement, URL safety and muted playback + explicit sound control. The fixture is **not** a connected integration or proof of playback on a target TV.

## Tests and next steps

`tv-composition-renderer.test.js` is a Node built-in test suite. Run `node --test tv-composition-renderer.test.js` where Node.js is installed. The browser fixture has its own manual test button. Before real integration: (1) review security/API contract, (2) design authenticated store/terminal API and layout persistence with authorization tests, (3) design minimum-field queue endpoint and explicit store opt-in/privacy behavior, (4) implement a separate adapter with schema validation and safe fallbacks, (5) add fixture-backed tests against a disposable non-production environment, (6) verify TV web and Android player behavior on actual devices, including autoplay/audio, portrait, offline, stale layout and teardown, then (7) open a separate reviewed integration PR. Do not connect real customer/order data or deploy this renderer until those steps are complete.