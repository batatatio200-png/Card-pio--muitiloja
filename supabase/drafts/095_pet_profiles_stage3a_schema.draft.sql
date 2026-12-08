-- Stage 3A schema draft: pet profile attributes, store options, service rules and booking snapshots.
-- Apply only to isolated TEST after 093_pet_profiles_stage1.draft.sql and 094_pet_profile_admin_rpcs.draft.sql.
-- This is NOT a production migration. Do not run in production without separate approval.

ALTER TABLE public.booking_pets
  ADD COLUMN IF NOT EXISTS breed text,
  ADD COLUMN IF NOT EXISTS birth_date date,
  ADD COLUMN IF NOT EXISTS coat_type text,
  ADD COLUMN IF NOT EXISTS sex text,
  ADD COLUMN IF NOT EXISTS is_neutered boolean,
  ADD COLUMN IF NOT EXISTS general_notes text;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.booking_pets'::regclass AND conname='booking_pets_breed_check') THEN
    ALTER TABLE public.booking_pets ADD CONSTRAINT booking_pets_breed_check CHECK (breed IS NULL OR length(trim(breed)) BETWEEN 1 AND 80);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.booking_pets'::regclass AND conname='booking_pets_birth_date_check') THEN
    ALTER TABLE public.booking_pets ADD CONSTRAINT booking_pets_birth_date_check CHECK (birth_date IS NULL OR birth_date<=current_date);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.booking_pets'::regclass AND conname='booking_pets_coat_type_check') THEN
    ALTER TABLE public.booking_pets ADD CONSTRAINT booking_pets_coat_type_check CHECK (coat_type IS NULL OR length(trim(coat_type)) BETWEEN 1 AND 60);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.booking_pets'::regclass AND conname='booking_pets_sex_check') THEN
    ALTER TABLE public.booking_pets ADD CONSTRAINT booking_pets_sex_check CHECK (sex IS NULL OR length(trim(sex)) BETWEEN 1 AND 30);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.booking_pets'::regclass AND conname='booking_pets_general_notes_check') THEN
    ALTER TABLE public.booking_pets ADD CONSTRAINT booking_pets_general_notes_check CHECK (general_notes IS NULL OR length(general_notes)<=4000);
  END IF;
END $$;

-- Store-configurable selectable values. If a store has no active rows for an option
-- type, the server uses the built-in Portuguese defaults defined in the RPC draft.
CREATE TABLE IF NOT EXISTS public.booking_pet_store_options (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  option_type text NOT NULL CHECK (option_type IN ('size','coat','grooming_style')),
  option_value text NOT NULL CHECK (length(trim(option_value)) BETWEEN 1 AND 80),
  display_order integer NOT NULL DEFAULT 0 CHECK (display_order BETWEEN 0 AND 10000),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id,store_id),
  UNIQUE (store_id,option_type,option_value)
);
CREATE INDEX IF NOT EXISTS booking_pet_store_options_active_idx
  ON public.booking_pet_store_options(store_id,option_type,is_active,display_order);
ALTER TABLE public.booking_pet_store_options ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.booking_pet_store_options FROM PUBLIC,anon,authenticated;

-- Exact (service, pet size, coat) override. Missing rule falls back to the
-- service's existing base price_cents and duration_minutes.
CREATE TABLE IF NOT EXISTS public.booking_service_pet_pricing_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  service_id uuid NOT NULL,
  size_label text NOT NULL CHECK (length(trim(size_label)) BETWEEN 1 AND 80),
  coat_type text NOT NULL CHECK (length(trim(coat_type)) BETWEEN 1 AND 80),
  price_cents integer NOT NULL CHECK (price_cents>=0),
  duration_minutes integer NOT NULL CHECK (duration_minutes BETWEEN 5 AND 1440),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (service_id,store_id) REFERENCES public.booking_services(id,store_id) ON DELETE CASCADE,
  UNIQUE (store_id,service_id,size_label,coat_type)
);
CREATE INDEX IF NOT EXISTS booking_service_pet_pricing_rules_lookup_idx
  ON public.booking_service_pet_pricing_rules(store_id,service_id,size_label,coat_type,is_active);
ALTER TABLE public.booking_service_pet_pricing_rules ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.booking_service_pet_pricing_rules FROM PUBLIC,anon,authenticated;

-- Snapshot selected pet attributes, grooming style and duration when booked.
-- Existing price_cents_snapshot remains the immutable price snapshot.
ALTER TABLE public.service_bookings
  ADD COLUMN IF NOT EXISTS pet_breed_snapshot text,
  ADD COLUMN IF NOT EXISTS pet_size_snapshot text,
  ADD COLUMN IF NOT EXISTS pet_coat_snapshot text,
  ADD COLUMN IF NOT EXISTS grooming_style_snapshot text,
  ADD COLUMN IF NOT EXISTS service_duration_minutes_snapshot integer;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.service_bookings'::regclass AND conname='service_bookings_duration_snapshot_check') THEN
    ALTER TABLE public.service_bookings ADD CONSTRAINT service_bookings_duration_snapshot_check
      CHECK (service_duration_minutes_snapshot IS NULL OR service_duration_minutes_snapshot BETWEEN 5 AND 1440);
  END IF;
END $$;

-- Consultation and public-created pet audit events contain only event type/field names,
-- never care-alert text. Public service-role bookings have no staff actor, hence NULL actor.
ALTER TABLE public.booking_pet_audit_events ALTER COLUMN actor_id DROP NOT NULL;
ALTER TABLE public.booking_pet_audit_events DROP CONSTRAINT IF EXISTS booking_pet_audit_events_event_type_check;
ALTER TABLE public.booking_pet_audit_events ADD CONSTRAINT booking_pet_audit_events_event_type_check
  CHECK (event_type IN ('created','updated','archived','viewed','created_public'));

COMMENT ON COLUMN public.booking_pets.care_alerts IS
  'Private tutor-reported care alerts. Never return from public catalog, availability, quote or appointment response.';
COMMENT ON COLUMN public.service_bookings.price_cents_snapshot IS
  'Immutable booked price, including an exact pet size/coat override when applicable.';
COMMENT ON COLUMN public.service_bookings.service_duration_minutes_snapshot IS
  'Immutable duration used to reserve the booked interval; later rule edits do not change this booking.';
COMMENT ON TABLE public.booking_pet_store_options IS
  'Private owner/admin-managed selectable pet sizes, coat types and grooming styles per store.';
COMMENT ON TABLE public.booking_service_pet_pricing_rules IS
  'Private exact service + size + coat price/duration overrides; absence of a rule uses service defaults.';
