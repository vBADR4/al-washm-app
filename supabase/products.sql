-- Merchandise shares existing approved-admin RLS and the public published feed.
-- Apply after schema.sql. No demo products are published by this script.
begin;
alter table public.content_items drop constraint if exists content_kind_valid;
alter table public.content_items add constraint content_kind_valid check (
  kind in ('club','news','match','player','achievement','album','video','standings','product')
);
alter table public.content_items drop constraint if exists content_published_provenance;
alter table public.content_items add constraint content_published_provenance check (
  not published or kind='product' or (source_url is not null and verified_at is not null)
);
alter table public.content_items drop constraint if exists content_product_valid;
alter table public.content_items add constraint content_product_valid check (
  kind<>'product' or (
    jsonb_typeof(details->'price_halalas')='number'
    and coalesce(details->>'price_halalas','') ~ '^[0-9]{1,10}$'
    and jsonb_typeof(details->'available') is not distinct from 'boolean'
    and (not published or (
      length(btrim(body)) between 1 and 20000
      and coalesce(image_url,'') ~ '^https://[^[:space:]]+$'
      and coalesce(details->>'purchase_url','') ~ '^https://[^[:space:]]+$'
    ))
  )
);
notify pgrst,'reload schema';
commit;
