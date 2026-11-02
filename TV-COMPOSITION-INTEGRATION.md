# TV composition ADM/player wiring — draft PR

## Proposed wiring
- Add per-terminal editor in ADM with catalog, image, video, clock, text and queue modules, drag-to-move and resize. Text and media settings use safe text inputs, no arbitrary HTML. Video is muted by default; renderer exposes explicit sound button. Queue is opt-in and excludes customer names.
- Use only dedicated versioned admin RPC read/save APIs (`get_tv_terminal_composition_admin` and `save_tv_terminal_composition_admin`), not direct table writes.
- Add TV secure path only when `APP_CONFIG.tv_composition_enabled === true`. Requires native `TV_DEVICE_CREDENTIALS.getDeviceSecret(terminalId)`; POST device id+secret to `/functions/v1/tv-device-session`, then bearer-scoped POST to `/functions/v1/tv-device-content`. No UUID-alone authorization. Any API/auth/layout failure returns to unchanged legacy player.
- Reuse core renderer with only the exact Supabase asset hostname and the vetted YouTube/Vimeo/Supabase video hosts. Renderer inserts text with text nodes, not HTML.

## Important implementation constraints
- The switch defaults off and is global config, not a UI write. It must only be enabled once secure APIs are live.
- Current unapplied draft SQL validator accepts only catalog/clock/text and not image/video/queue. ADM blocks saves that include unsupported types (no partial save). To realize all requested content types, a reviewed server migration is required.
- Device-secret bridge and both edge functions are contracts only and not deployed. With absent config/bridge/API, existing playlist/TV behavior remains the path. Renderer fallback alone does not claim composition is live.
- No migration applied, real Supabase session/read/write, real device pairing/configuration, paid test branch, deployment or order mutation occurred.

## Testing
Python static integration assertions and mock/fake secure-API contract tests use synthetic identifiers/orders only; there is no network/Supabase access in tests. Node.js is unavailable, so upstream Node renderer suite was not run here. Draft requires isolated end-to-end API + migration tests and Android secret storage before an opt-in rollout.
