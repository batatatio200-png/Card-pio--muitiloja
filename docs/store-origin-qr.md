# Per-store fixed origin and QR links (draft)

The store ADM now offers a fixed QR origin during the store's pending registration/onboarding flow and later under **Loja → Localização fixa e QR da loja**. It requests device geolocation only after the owner/admin taps the button, reports the browser's approximate accuracy, and does not save automatically. The owner can tap/drag the map marker or edit coordinates/locality, then explicitly confirm the save. Permission denied, unsupported geolocation, and timeout have manual-map guidance.

The ADM calls the owner-scoped `get_store_qr_origins_for_owner` and `save_store_qr_origin` RPCs. It stores one store-level key (`loja`) with the store's current public name; the QR URL helper preserves `loja=<slug>` and `mesa=<n>` while adding `origem=loja` only after a saved active origin is returned. Thus existing links stay unchanged when there is no saved origin. The visitor's GPS is never requested. Public partner proximity uses the origin attached to the QR, not visitor coordinates.

The source contract test includes a synthetic URL round-trip and SQL/source authorization assertions. It makes no Supabase calls, creates no order/payment, and does not exercise browser permission UI.

## Release boundary / dependencies

- SQL schema/RPC dependencies are already present in `supabase/drafts/077_partner_location_proximity.draft.sql`; this draft feature migration is not represented as production-applied. It must be independently reconciled/reviewed and applied before these ADM RPC calls can succeed. No production migration or data write was made.
- This PR does not change any existing store origin. In particular, Tio Batata's approximate Suzano location is untouched.
- Partner management/approval stays gated as previously scoped to the Tio Batata pilot and platform-owner review. Store owners/admins only manage their own store's origin; this does not add partner CRUD access.
- The existing client/admin QR generation scope is table links/print cards. QRs retain their store slug and table number; standalone storefront link is also updated to show the saved origin key.
