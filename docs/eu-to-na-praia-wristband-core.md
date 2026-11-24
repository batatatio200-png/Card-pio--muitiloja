# Eu Tô Na Praia — wristband core (draft)

This is a backend foundation only. It is deliberately not wired to the existing prototype page, not deployed, and not enabled for any real family. Do not run `supabase/064_wristband_private_core.sql` against the shared/production project.

## MultiLoja fit

- Reuses the existing `public.stores` tenant row and `public.store_members` owner/admin identity; this is not a separate store database or a second order/table system. Each commissioned Eu Tô Na Praia storefront will use its own MultiLoja store context and modules (tables and related operations remain the platform's existing ones).
- The first draft limits an authenticated guardian account to one store and two child profiles total. `guardian_accounts.user_id` is the account boundary; a row lock serializes profile creation before counting, so two concurrent creates cannot exceed two.
- This schema does **not** yet implement feature licensing, store acceptance, family enrollment, business invitations, or tenant opt-in. Before activation, add a server-enforced Eu Tô Na Praia entitlement/consent gate integrated with platform licensing and the store's signed/accepted state. A store membership is not proof of business consent or contract.
- Future invited storefronts need isolated tenant views and explicit, separately recorded actions such as “Gostei”, “Aceito”, “Sou responsável” and “Quero assinar”. No such action is implemented here, and no action implies agreement in this draft.

## Data and QR boundary

- A manager RPC saves the adult contact in a private schema. Direct table grants and policies are absent; authenticated clients receive only narrow RPCs. Phone is never returned by the anonymous scan RPC.
- Each QR secret is 256 random bits, returned once to the signed-in owner, stored only as SHA-256, and invalidated on rotation/revocation. Do not log QR secrets or place them in analytics/referrers. QR scan lookup discloses only the store name and the child name/manual meeting point/guardian first name whose individual switches are on.
- The resolver has a per-profile minute bucket (30 scans/minute), not a network/IP abuse defense. Production requires an Edge/WAF layer rate limit, monitoring and an incident procedure; do not expose this RPC as a finished public service before that layer exists.
- The manual meeting point is family-entered text, never GPS. The public page still must display “Você encontrou esta criança? Procure o salva-vidas mais próximo”.

## Call button — honest options, not selected

No call routing is implemented and no price/vendor is assumed. A direct `tel:` action hides the number in page text but gives it to the visitor's phone dialer and therefore is not anonymous. To keep it from the visitor/device, evaluate a purchased call-masking/relay provider or a human-mediated call workflow; both need privacy/legal review, vendor/coverage/cost approval, abuse controls and operational fallback. Until that decision and a tested service exist, render no real call action.

## Required pre-activation gates

1. Review this SQL against the actual current migrations, roles, extension schema and MultiLoja licensing/consent contracts; inspect the complete function definitions, grants, owner and RLS behavior.
2. Apply only to an isolated disposable Supabase project with synthetic accounts/stores. Test two-user isolation, concurrent limit (2 succeeds, 3rd fails), opt-in combinations, QR entropy/hash/no plaintext, rotation/revocation, malformed/unknown QR, store unpublished/disabled, grants/RLS and phone non-disclosure. Destroy all fixtures afterward.
3. Add a tenant feature-entitlement gate and a separate business consent/signature lifecycle before any shop/store can activate this module.
4. Build authenticated account screens, QR issuance/print/rotation, public scan page, monitoring and approved call workflow; test client and ADM independently.
5. Security/privacy review, legal/guardian consent and launch approval. Until all gates pass, no migration, production deploy or real child/contact data.

## Current verification status

Read-only Supabase reconnaissance only: the shared project has `public.stores`, `public.store_members`, `pgcrypto` installed in `extensions`, and a single existing store marked approved. No writes, migrations, deployments, live child data or Tio Batata settings were changed. This draft has not been run against any PostgreSQL database; static contract checks are separate and are not a security audit.
