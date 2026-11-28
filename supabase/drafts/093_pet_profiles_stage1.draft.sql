-- Stage 1: private pet profiles and safe appointment-to-pet linkage.
-- Draft only. Apply and validate in the isolated TEST project before any production migration.
-- Reuses the store-scoped booking_customers and service_bookings core; no separate agenda per vertical.

CREATE TABLE public.booking_pets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  species text NOT NULL CHECK (length(trim(species)) BETWEEN 1 AND 60),
  size_label text CHECK (size_label IS NULL OR length(trim(size_label)) BETWEEN 1 AND 40),
  care_alerts text CHECK (care_alerts IS NULL OR length(care_alerts)<=4000),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id,store_id,customer_id),
  FOREIGN KEY (customer_id,store_id)
    REFERENCES public.booking_customers(id,store_id) ON DELETE RESTRICT
);
CREATE INDEX booking_pets_customer_active_idx
  ON public.booking_pets(store_id,customer_id,is_active,name);

-- A pet can be linked only to an appointment belonging to the same store and tutor.
-- NULL pet_id preserves compatibility for existing non-pet appointments during rollout.
ALTER TABLE public.service_bookings
  ADD COLUMN pet_id uuid;
ALTER TABLE public.service_bookings
  ADD CONSTRAINT service_bookings_pet_customer_store_fk
  FOREIGN KEY (pet_id,store_id,customer_id)
  REFERENCES public.booking_pets(id,store_id,customer_id) ON DELETE RESTRICT;
CREATE INDEX service_bookings_pet_history_idx
  ON public.service_bookings(store_id,pet_id,starts_at DESC)
  WHERE pet_id IS NOT NULL;

-- Private audit trail for profile/care-alert changes. Profile writes will be
-- performed by authenticated store-scoped RPCs in the next implementation slice.
CREATE TABLE public.booking_pet_audit_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  pet_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  actor_id uuid NOT NULL REFERENCES auth.users(id),
  event_type text NOT NULL CHECK (event_type IN ('created','updated','archived')),
  details jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (pg_column_size(details)<=12000),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (pet_id,store_id,customer_id)
    REFERENCES public.booking_pets(id,store_id,customer_id) ON DELETE CASCADE
);
CREATE INDEX booking_pet_audit_history_idx
  ON public.booking_pet_audit_events(store_id,pet_id,created_at DESC);

ALTER TABLE public.booking_pets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_pet_audit_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.booking_pets,public.booking_pet_audit_events FROM PUBLIC,anon,authenticated;

COMMENT ON TABLE public.booking_pets IS
  'Private pet profile scoped to one store and one booking customer; care alerts are tutor-reported operational notes, not veterinary diagnoses.';
COMMENT ON COLUMN public.booking_pets.care_alerts IS
  'Private tutor-reported allergies, sensitivities, products to avoid, and handling notes; do not expose publicly.';
COMMENT ON TABLE public.booking_pet_audit_events IS
  'Private actor-stamped audit history for pet-profile changes; read/write only through authorized store-scoped server functions.';
COMMENT ON COLUMN public.service_bookings.pet_id IS
  'Optional pet link during additive rollout; composite FK enforces that pet, customer, and appointment belong to the same store.';
