-- Unified, additive booking foundation. Draft for isolated TEST validation; do not merge or apply to production yet.
-- Shared by salons, beauty/personal care, pet services, dental/health appointments,
-- automotive workshops/consultations, and lodging/camping. Brand-specific UI and flows stay configurable.

CREATE TABLE public.booking_services (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  description text,
  booking_kind text NOT NULL DEFAULT 'appointment' CHECK (booking_kind IN ('appointment','stay')),
  duration_minutes integer CHECK (duration_minutes IS NULL OR duration_minutes BETWEEN 5 AND 1440),
  price_cents integer CHECK (price_cents IS NULL OR price_cents >= 0),
  deposit_cents integer CHECK (deposit_cents IS NULL OR deposit_cents >= 0),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, store_id),
  CHECK ((booking_kind='appointment' AND duration_minutes IS NOT NULL) OR booking_kind='stay'),
  CHECK (price_cents IS NULL OR deposit_cents IS NULL OR deposit_cents <= price_cents)
);
CREATE INDEX booking_services_store_active_idx ON public.booking_services(store_id,is_active,name);

CREATE TABLE public.booking_resources (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  resource_kind text NOT NULL CHECK (resource_kind IN ('professional','room','chair','bay','unit','vehicle','other')),
  capacity integer NOT NULL DEFAULT 1 CHECK (capacity BETWEEN 1 AND 1000),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, store_id)
);
CREATE INDEX booking_resources_store_active_idx ON public.booking_resources(store_id,is_active,resource_kind);

CREATE TABLE public.booking_service_resources (
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  service_id uuid NOT NULL,
  resource_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (store_id,service_id,resource_id),
  FOREIGN KEY (service_id,store_id) REFERENCES public.booking_services(id,store_id) ON DELETE CASCADE,
  FOREIGN KEY (resource_id,store_id) REFERENCES public.booking_resources(id,store_id) ON DELETE CASCADE
);

CREATE TABLE public.booking_settings (
  store_id uuid PRIMARY KEY REFERENCES public.stores(id) ON DELETE CASCADE,
  timezone text NOT NULL DEFAULT 'America/Sao_Paulo',
  minimum_notice_minutes integer NOT NULL DEFAULT 120 CHECK (minimum_notice_minutes BETWEEN 0 AND 10080),
  days_ahead integer NOT NULL DEFAULT 30 CHECK (days_ahead BETWEEN 1 AND 365),
  slot_interval_minutes integer NOT NULL DEFAULT 15 CHECK (slot_interval_minutes BETWEEN 5 AND 120),
  public_listing_enabled boolean NOT NULL DEFAULT false,
  require_manual_confirmation boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.booking_availability (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  resource_id uuid,
  weekday_iso smallint NOT NULL CHECK (weekday_iso BETWEEN 1 AND 7),
  is_open boolean NOT NULL DEFAULT false,
  opens_at time,
  closes_at time,
  UNIQUE (id,store_id),
  FOREIGN KEY (resource_id,store_id) REFERENCES public.booking_resources(id,store_id) ON DELETE CASCADE,
  CHECK ((is_open AND opens_at IS NOT NULL AND closes_at IS NOT NULL AND closes_at>opens_at)
      OR (NOT is_open AND opens_at IS NULL AND closes_at IS NULL))
);
-- Multiple windows per day are allowed (e.g. a lunch break); the schedule RPC rejects overlaps.
CREATE INDEX booking_availability_store_day_idx ON public.booking_availability(store_id,weekday_iso) WHERE resource_id IS NULL;
CREATE INDEX booking_availability_resource_day_idx ON public.booking_availability(store_id,resource_id,weekday_iso) WHERE resource_id IS NOT NULL;

CREATE TABLE public.booking_customers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 120),
  phone text NOT NULL CHECK (length(trim(phone)) BETWEEN 8 AND 30),
  phone_digits text NOT NULL CHECK (phone_digits ~ '^[0-9]{8,15}$'),
  email text CHECK (email IS NULL OR length(email)<=254),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id,store_id),
  UNIQUE (store_id,phone_digits)
);
CREATE INDEX booking_customers_store_name_idx ON public.booking_customers(store_id,lower(display_name));

CREATE TABLE public.service_bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL,
  service_id uuid,
  resource_id uuid,
  booking_kind text NOT NULL CHECK (booking_kind IN ('appointment','stay')),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','awaiting_deposit','confirmed','completed','cancelled','no_show')),
  expires_at timestamptz NOT NULL DEFAULT (now()+interval '30 minutes'),
  guest_count integer CHECK (guest_count IS NULL OR guest_count BETWEEN 1 AND 50),
  stay_nights integer CHECK (stay_nights IS NULL OR stay_nights BETWEEN 1 AND 365),
  total_price_cents_snapshot bigint CHECK (total_price_cents_snapshot IS NULL OR total_price_cents_snapshot>=0),
  deposit_status text NOT NULL DEFAULT 'not_required' CHECK (deposit_status IN ('not_required','pending','verified','refunded')),
  service_name_snapshot text NOT NULL CHECK (length(trim(service_name_snapshot)) BETWEEN 1 AND 120),
  price_cents_snapshot integer CHECK (price_cents_snapshot IS NULL OR price_cents_snapshot>=0),
  deposit_cents_snapshot integer CHECK (deposit_cents_snapshot IS NULL OR deposit_cents_snapshot>=0),
  customer_note text CHECK (customer_note IS NULL OR length(customer_note)<=1000),
  created_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id,store_id),
  FOREIGN KEY (customer_id,store_id) REFERENCES public.booking_customers(id,store_id),
  FOREIGN KEY (service_id,store_id) REFERENCES public.booking_services(id,store_id),
  FOREIGN KEY (resource_id,store_id) REFERENCES public.booking_resources(id,store_id),
  CHECK (ends_at>starts_at),
  CHECK ((booking_kind='appointment' AND service_id IS NOT NULL)
      OR (booking_kind='stay' AND resource_id IS NOT NULL)),
  CHECK (deposit_cents_snapshot IS NULL OR price_cents_snapshot IS NULL OR deposit_cents_snapshot<=price_cents_snapshot)
);
CREATE INDEX service_bookings_store_time_idx ON public.service_bookings(store_id,starts_at);
CREATE INDEX service_bookings_customer_history_idx ON public.service_bookings(store_id,customer_id,starts_at DESC);
CREATE INDEX service_bookings_resource_time_idx ON public.service_bookings(store_id,resource_id,starts_at,ends_at)
  WHERE resource_id IS NOT NULL AND status IN ('requested','awaiting_deposit','confirmed');

-- Append-only private visit/service record: treatment completed, work performed,
-- follow-up recommendation. Never exposed to anonymous visitors or other stores.
CREATE TABLE public.booking_service_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id uuid NOT NULL REFERENCES public.stores(id) ON DELETE CASCADE,
  booking_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  summary text NOT NULL CHECK (length(trim(summary)) BETWEEN 1 AND 2000),
  private_notes text CHECK (private_notes IS NULL OR length(private_notes)<=5000),
  follow_up_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (booking_id,store_id) REFERENCES public.service_bookings(id,store_id) ON DELETE CASCADE,
  FOREIGN KEY (customer_id,store_id) REFERENCES public.booking_customers(id,store_id)
);
CREATE INDEX booking_service_records_customer_history_idx ON public.booking_service_records(store_id,customer_id,created_at DESC);

-- Tenant-isolated tables: access is through store-scoped authenticated RPCs added in the next slice.
ALTER TABLE public.booking_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_resources ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_service_resources ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_service_records ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.booking_services,public.booking_resources,public.booking_service_resources,public.booking_settings,public.booking_availability,
  public.booking_customers,public.service_bookings,public.booking_service_records FROM PUBLIC,anon,authenticated;

COMMENT ON TABLE public.booking_service_resources IS 'Explicit store-scoped mapping of services to eligible staff, rooms, bays, or units.';
COMMENT ON TABLE public.booking_customers IS 'Customer identity scoped to one store; phone_digits is used only for that store''s repeat-customer matching.';
COMMENT ON TABLE public.service_bookings IS 'Shared appointment or stay reservation lifecycle; resource/service labels and prices are snapshotted.';
COMMENT ON TABLE public.booking_service_records IS 'Private, store-scoped append-only visit/service history; may contain sensitive information.';
