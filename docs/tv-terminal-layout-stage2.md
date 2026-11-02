# TV terminal layout editor — isolated mock stage

This branch extends PR #46 without mounting or invoking the editor from `admin.html`. `tv-terminal-layout-editor-preview.html` is standalone and intentionally uses fictional terminal/store fixtures plus an in-memory mock service. The preview's save does not persist past page reload and is not a live store integration.

## Added safeguards
- Adapter selection generation token discards stale load responses; a changed store identity fails closed.
- Unsaved drafts are maintained on version conflicts. Edits made while an RPC save is pending remain dirty instead of being falsely marked saved; terminal switching is blocked during saves.
- Numeric input parsing rejects empty values instead of coercing `''` to zero; layout validation rejects unexpected fields, duplicate IDs, invalid bounds and non-finite values.
- UI uses DOM construction and `textContent` for user-controlled titles; no HTML interpolation for title values. Keyboard-operable controls, labels, focus-visible treatment, live status, responsive desktop/mobile layout.
- The adapter's only write call is the allowlisted optimistic-version save RPC. No table writes, migrations, actual Supabase clients, terminal pairing, order data or device authentication are included.

## Test status and remaining checks
A new Node built-in `node:test` suite covers selection races, store-change guard, allowlisted RPC access, optimistic save, conflicts and edits during save. It must be run with `node --test tv-terminal-admin-adapter.v2.test.js`; this execution sandbox has no Node runtime/compiler, so the suite could not be executed here. The preview is a fictional fixture, not browser/device or Supabase integration testing. Do not treat this stage as production-ready or mount it into the operational ADM until tests run in CI and there is reviewed/authenticated server integration. Device authentication and real player rendering remain unimplemented.