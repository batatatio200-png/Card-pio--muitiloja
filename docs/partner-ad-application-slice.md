# Tio Batata paid partner advertising — PR #76 scope

## In this PR
- Public form for Tio Batata applicants chooses one Master-configured position and uploads a JPG/PNG/WebP image (up to 5 MB); the browser decodes and re-encodes it as WebP and rejects SVG, unsupported MIME, undecodable images and files over 20 MP. Uploads go to a dedicated private `partner-ad-pending` bucket, not `store-assets`. The public application record is pending-only; applicant email and uploaded asset remain private until an approved publication is visible. Anonymous applicants cannot transition status or publish.
- The Master configures each placement independently: five home featured carousel slots, nearby-list highlight, post-order highlight and sticky-menu highlight. Every slot has its own nullable price, but only a priced, explicitly opened, unoccupied slot appears in the application form. Submission snapshots the exact configured price. No slot is seeded, opened or priced by this change.
- Master alone requests payment, manually confirms receipt, approves (which creates a publication for the exact purchased slot), rejects, or deactivates. Approval locks/rechecks the requested slot and refuses closed/unpriced/occupied positions; a unique active-per-slot constraint prevents double occupancy. Public ad output contains approved creative/content only and never applicant email.
- Approved home featured placements are queried into the existing partner carousel. Other paid surfaces are represented in inventory/application/review and public projection, but not all have a storefront renderer yet.

## Explicit follow-up (not implemented or live)
1. Nearby list: merge the paid `nearby-highlight` into the existing `get_qr_nearby_partners` output with paid highlight first regardless of its Haversine distance, then preserve distance order for ordinary partners. Do not modify or replace the distance calculation.
2. Post-order: render its own paid highlight on the completed-order/checkout surface.
3. Menu: add the sticky paid partner banner while categories/items scroll, with the store/kiosk logo first and store menu/items (including drinks) below. Keep this separate from the home featured carousel.
4. Run draft `080_partner_ad_applications.draft.sql` on an isolated Supabase project, exercise upload/privacy/authorization/concurrent slot-locking and all transitions, then review the exact migration before considering production application. The migration remains a draft until that isolated runtime verification passes. No production inventory/pricing/listing or Tio Batata publication status was changed by this PR work.

No payment gateway is integrated. Payment confirmation is manual and must follow the real bank check. Do not tell an advertiser their ad is live until payment is confirmed and Master approves. Keep repository private.
