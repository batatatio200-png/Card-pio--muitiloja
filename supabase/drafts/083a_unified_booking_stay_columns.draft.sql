-- Additive stay snapshots. Apply after 083 core and before 084 admin RPCs,
-- because booking_admin_list_bookings returns these fields.
ALTER TABLE public.service_bookings
  ADD COLUMN IF NOT EXISTS guest_count integer CHECK (guest_count IS NULL OR guest_count BETWEEN 1 AND 50),
  ADD COLUMN IF NOT EXISTS stay_nights integer CHECK (stay_nights IS NULL OR stay_nights BETWEEN 1 AND 365),
  ADD COLUMN IF NOT EXISTS total_price_cents_snapshot bigint CHECK (total_price_cents_snapshot IS NULL OR total_price_cents_snapshot>=0);
