ALTER TABLE public.store_tv_settings
  ADD COLUMN IF NOT EXISTS order_notification_image_url text
  CHECK (order_notification_image_url IS NULL OR order_notification_image_url ~ '^https://');
