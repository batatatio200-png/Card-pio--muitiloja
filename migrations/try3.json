alter table public.store_tv_settings
  add column if not exists tv_template_config jsonb;

alter table public.store_tv_settings
  drop constraint if exists store_tv_settings_template_config_check;

alter table public.store_tv_settings
  add constraint store_tv_settings_template_config_check check (
    tv_template_config is null or (
      jsonb_typeof(tv_template_config) = 'object'
      and tv_template_config ?& array['version','type','title','description','duration_seconds']
      and tv_template_config - 'version' - 'type' - 'title' - 'description' - 'duration_seconds' = '{}'::jsonb
      and jsonb_typeof(tv_template_config->'version') = 'number'
      and tv_template_config->>'version' = '1'
      and tv_template_config->>'type' = 'welcome'
      and jsonb_typeof(tv_template_config->'title') = 'string'
      and char_length(tv_template_config->>'title') between 1 and 90
      and jsonb_typeof(tv_template_config->'description') = 'string'
      and char_length(tv_template_config->>'description') <= 300
      and jsonb_typeof(tv_template_config->'duration_seconds') = 'number'
      and (tv_template_config->>'duration_seconds')::numeric between 5 and 300
      and (tv_template_config->>'duration_seconds')::numeric = trunc((tv_template_config->>'duration_seconds')::numeric)
    )
  );
