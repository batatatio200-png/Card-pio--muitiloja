# Store-owned fixed origin and QR links

The store ADM offers a fixed QR origin during pending store onboarding and under **Loja → Localização fixa e QR da loja**. The browser requests geolocation only after an owner/admin taps **Usar localização deste celular**. It displays the approximate browser accuracy, does not save automatically, and lets the owner adjust the marker or coordinates/locality before explicitly confirming the save. Permission denied, unavailable geolocation, and timeout have manual-map guidance. Visitors are never asked for their GPS.

The saved key is store-scoped (`loja`). Once the active origin is saved, new storefront/table URLs and printed QRs add `origem=loja` while preserving `loja=<slug>` and `mesa=<n>`. No origin is added before the owner confirms the save. The origin key is opaque; coordinates stay in protected tables and are not encoded in QR URLs.

## Live schema reconciliation and rollout

Production already has `store_locations`, `store_qr_origins`, and the original `save_store_qr_origin` / `get_store_qr_origins_for_owner` RPC signatures from migration `20261123020500` (`partner_location_proximity_20261122`). However, the live definitions were later narrowed to the platform admin and Tio Batata rollout, so the presence of the tables/RPCs alone does not make this UI usable to store owners. `081_store_qr_owner_scoped_access.draft.sql` is a separate forward-only migration that changes only these two functions and their execute grants to require `public.is_store_admin(p_store_id)`; it does not create tables or change existing rows. Apply that migration before release.

The migration does not populate or edit any store origin. Tio Batata's existing approximate Suzano location remains untouched. The owner must later choose **Usar localização deste celular**, review/adjust the map point, and explicitly confirm to save; only then will newly generated QR links include `origem=loja`.

The source-contract test covers the explicit opt-in UI, owner/admin gate, coordinate constraints, function scope, and a synthetic QR URL round-trip. The runtime SQL harness uses synthetic test rows in a transaction ending in `ROLLBACK`; it does not create orders or payments. Browser permission and physical phone GPS behavior still need owner-side confirmation in the actual device/browser.
