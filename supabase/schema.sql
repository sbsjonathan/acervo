begin;

create table if not exists public.catalog_images (
  id uuid primary key,
  owner_id uuid references auth.users(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  category text check (char_length(btrim(category)) between 1 and 80),
  description text not null default '' check (char_length(description) <= 1000),
  tags text[] not null default '{}' check (cardinality(tags) <= 15),
  width integer not null check (width > 0),
  height integer not null check (height > 0),
  file_name text not null check (char_length(file_name) between 1 and 255),
  file_size integer not null check (file_size between 1 and 10485760),
  storage_path text not null unique,
  created_at timestamptz not null default now()
);

alter table public.catalog_images
  add column if not exists author text,
  add column if not exists slot integer,
  alter column category drop not null,
  alter column owner_id drop not null,
  drop constraint if exists catalog_images_check,
  drop constraint if exists catalog_images_storage_path_check,
  drop constraint if exists catalog_images_author_check,
  drop constraint if exists catalog_images_slot_check,
  drop constraint if exists catalog_images_slot_key;

alter table public.catalog_images
  add constraint catalog_images_storage_path_check check (
    storage_path ~ ('^' || coalesce(owner_id::text, 'token') || '/' || id::text || '[.](jpg|png|webp|gif|avif)$')
    or (owner_id is null and storage_path ~ ('^token/' || id::text
      || '/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}-[0-9a-f]{64}[.](jpg|png|webp|gif|avif)$'))
  ),
  add constraint catalog_images_author_check check (char_length(btrim(author)) between 1 and 80),
  add constraint catalog_images_slot_check check (slot between 1 and 30),
  add constraint catalog_images_slot_key unique (slot);

create index if not exists catalog_images_date_id_idx
  on public.catalog_images (created_at desc, id desc);

alter table public.catalog_images
  add column if not exists parent_id uuid,
  add column if not exists client_upload_id uuid,
  add column if not exists favorite boolean,
  add column if not exists cover_id uuid generated always as (case when slot is not null then id end) stored;

create unique index if not exists catalog_images_cover_id_key
  on public.catalog_images (cover_id);
create unique index if not exists catalog_images_client_upload_id_key
  on public.catalog_images (client_upload_id) where client_upload_id is not null;
create index if not exists catalog_images_parent_id_idx
  on public.catalog_images (parent_id) where parent_id is not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.catalog_images'::regclass and conname = 'catalog_images_variant_check'
  ) then
    alter table public.catalog_images add constraint catalog_images_variant_check check (
      (parent_id is null or slot is null) and (client_upload_id is null or parent_id is not null)
    );
  end if;
end
$$;

alter table public.catalog_images enable row level security;
revoke all on table public.catalog_images from public, anon, authenticated;
grant select on table public.catalog_images to anon, authenticated;
grant insert on table public.catalog_images to authenticated;
revoke update on table public.catalog_images from service_role;
grant select, insert on table public.catalog_images to service_role;
grant update (author, category, favorite) on table public.catalog_images to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'catalog-images',
  'catalog-images',
  true,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/avif']
)
on conflict (id) do nothing;

do $$
begin
  if not exists (
    select 1 from storage.buckets
    where id = 'catalog-images' and public and file_size_limit = 10485760
      and allowed_mime_types @> array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/avif']
      and allowed_mime_types <@ array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/avif']
  ) then
    raise exception 'Já existe um bucket catalog-images com configurações diferentes das exigidas pelo catálogo.';
  end if;
end
$$;

drop policy if exists catalog_images_read on public.catalog_images;
create policy catalog_images_read
  on public.catalog_images for select to anon, authenticated
  using (true);

drop policy if exists catalog_images_insert on public.catalog_images;
create policy catalog_images_insert
  on public.catalog_images for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and slot is null
    and parent_id is null
    and favorite is null
    and exists (
      select 1 from storage.objects as object
      where object.bucket_id = 'catalog-images' and object.name = storage_path
    )
  );

drop policy if exists catalog_files_insert on storage.objects;
create policy catalog_files_insert
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'catalog-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and cardinality(storage.foldername(name)) = 1
    and storage.filename(name) ~ '^[a-f0-9-]{36}[.](jpg|png|webp|gif|avif)$'
  );

drop policy if exists catalog_files_read_own on storage.objects;
create policy catalog_files_read_own
  on storage.objects for select to authenticated
  using (
    bucket_id = 'catalog-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists catalog_files_cleanup on storage.objects;
create policy catalog_files_cleanup
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'catalog-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and not exists (
      select 1 from public.catalog_images as picture where picture.storage_path = name
    )
  );

create or replace function public.replace_catalog_image(
  p_image_id uuid,
  p_expected_path text,
  p_new_path text,
  p_width integer,
  p_height integer,
  p_file_name text,
  p_file_size integer
)
returns setof public.catalog_images
language sql
security definer
set search_path = ''
as $$
  update public.catalog_images as image
  set storage_path = p_new_path,
      width = p_width,
      height = p_height,
      file_name = p_file_name,
      file_size = p_file_size
  where image.id = p_image_id
    and image.storage_path = p_expected_path
    and image.owner_id is null
    and (image.slot is not null or image.parent_id is not null)
    and p_new_path <> p_expected_path
    and p_new_path ~ ('^token/' || p_image_id::text
      || '/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}-[0-9a-f]{64}[.](jpg|png|webp|gif|avif)$')
    and exists (
      select 1 from storage.objects as object
      where object.bucket_id = 'catalog-images' and object.name = p_new_path
      for key share
    )
  returning image.*;
$$;

revoke all on function public.replace_catalog_image(uuid, text, text, integer, integer, text, integer)
  from public, anon, authenticated;
grant execute on function public.replace_catalog_image(uuid, text, text, integer, integer, text, integer)
  to service_role;

do $$
begin
  if exists (
    select 1 from pg_constraint
    where conrelid = 'public.catalog_images'::regclass
      and conname = 'catalog_images_parent_id_fkey'
      and (not condeferrable or confupdtype <> 'a' or confdeltype <> 'a')
  ) then
    alter table public.catalog_images drop constraint catalog_images_parent_id_fkey;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.catalog_images'::regclass and conname = 'catalog_images_parent_id_fkey'
  ) then
    alter table public.catalog_images
      add constraint catalog_images_parent_id_fkey foreign key (parent_id)
      references public.catalog_images (cover_id) deferrable initially immediate;
  end if;
end
$$;

create table if not exists public.catalog_image_deletions (
  image_id uuid primary key,
  storage_path text not null,
  album_slot integer not null,
  promoted_id uuid,
  client_upload_id uuid,
  promoted_upload_id uuid,
  storage_cleaned boolean not null default false
);

alter table public.catalog_image_deletions enable row level security;
revoke all on table public.catalog_image_deletions from public, anon, authenticated, service_role;
revoke delete on table public.catalog_images from service_role;

create or replace function public.reject_retired_catalog_upload()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.catalog_image_deletions as discarded
    where new.client_upload_id in (discarded.client_upload_id, discarded.promoted_upload_id)
  ) then
    raise exception 'Esta variação já foi movida ou excluída.' using errcode = 'PT410';
  end if;
  return null;
end;
$$;

revoke all on function public.reject_retired_catalog_upload() from public, anon, authenticated, service_role;
drop trigger if exists reject_retired_catalog_upload on public.catalog_images;
create trigger reject_retired_catalog_upload
  after insert on public.catalog_images for each row
  when (new.client_upload_id is not null)
  execute function public.reject_retired_catalog_upload();

create or replace function public.delete_catalog_image(
  p_image_id uuid,
  p_expected_path text,
  p_cleanup_only boolean default false,
  p_mark_cleaned boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.catalog_images%rowtype;
  receipt public.catalog_image_deletions%rowtype;
  promoted uuid;
  promoted_upload uuid;
  promoted_image jsonb;
  album integer;
begin
  if not p_cleanup_only then
    select * into target from public.catalog_images as photo where photo.id = p_image_id for update;
  end if;

  if target.id is not null then
    if target.owner_id is not null or (target.slot is null and target.parent_id is null) then
      return jsonb_build_object('outcome', 'forbidden');
    end if;
    if target.storage_path is distinct from p_expected_path then
      return jsonb_build_object('outcome', 'conflict', 'currentImage', to_jsonb(target));
    end if;

    album := target.slot;
    if album is null then
      select photo.slot into strict album from public.catalog_images as photo where photo.cover_id = target.parent_id;
    else
      select variation.id, variation.client_upload_id into promoted, promoted_upload
      from public.catalog_images as variation
      where variation.parent_id = target.id
      order by variation.created_at, variation.id
      limit 1 for update;

      if promoted is not null then
        -- Move the cover key after freeing the unique slot, then attach the surviving variations.
        set constraints public.catalog_images_parent_id_fkey deferred;
        update public.catalog_images set slot = null where id = target.id;
        update public.catalog_images set slot = album, parent_id = null, client_upload_id = null where id = promoted;
        update public.catalog_images set parent_id = promoted where parent_id = target.id;
        set constraints public.catalog_images_parent_id_fkey immediate;
      end if;
    end if;

    delete from public.catalog_images where id = target.id;
    insert into public.catalog_image_deletions (image_id, storage_path, album_slot, promoted_id, client_upload_id, promoted_upload_id)
    values (target.id, target.storage_path, album, promoted, target.client_upload_id, promoted_upload)
    returning * into receipt;
  else
    if p_cleanup_only and p_mark_cleaned then
      update public.catalog_image_deletions as discarded set storage_cleaned = true
      where discarded.image_id = p_image_id and discarded.storage_path = p_expected_path
      returning * into receipt;
    else
      select * into receipt from public.catalog_image_deletions as discarded
      where discarded.image_id = p_image_id and discarded.storage_path = p_expected_path;
    end if;
    if not found then return jsonb_build_object('outcome', 'missing'); end if;
  end if;

  select to_jsonb(photo) into promoted_image from public.catalog_images as photo
  where photo.id = receipt.promoted_id and photo.slot = receipt.album_slot;
  return jsonb_build_object(
    'outcome', 'deleted', 'deletedId', receipt.image_id, 'storagePath', receipt.storage_path,
    'slot', receipt.album_slot, 'promotedId', receipt.promoted_id, 'promotedImage', promoted_image,
    'storageCleaned', receipt.storage_cleaned
  );
end;
$$;

revoke all on function public.delete_catalog_image(uuid, text, boolean, boolean) from public, anon, authenticated;
grant execute on function public.delete_catalog_image(uuid, text, boolean, boolean) to service_role;

-- Keep originals for recovery while returning the numbered slot to the catalog.
create table if not exists public.catalog_image_archive (
  id uuid primary key,
  deleted_with uuid not null,
  deleted_at timestamptz not null default now(),
  image jsonb not null
);
alter table public.catalog_image_archive enable row level security;
revoke all on public.catalog_image_archive from public, anon, authenticated, service_role;

create or replace function public.archive_catalog_image(p_image_id uuid, p_expected_paths text[])
returns void language plpgsql security definer set search_path = '' as $$
declare
  target public.catalog_images;
  actual_paths text[];
begin
  select * into target from public.catalog_images where id = p_image_id for update;
  if not found then
    -- A retry after a lost response must not touch a new occupant of the slot.
    if exists (select 1 from public.catalog_image_archive where id = p_image_id) then return; end if;
    raise exception using errcode = 'P0002', message = 'image_not_found';
  end if;
  if target.owner_id is not null or (target.slot is null and target.parent_id is null) then
    raise exception using errcode = '42501', message = 'unmanaged_image';
  end if;
  -- The parent lock excludes new children. Lock existing ones before comparing
  -- the exact file versions that appeared in the confirmation dialog.
  perform id from public.catalog_images where parent_id = p_image_id order by id for update;
  select array_agg(storage_path order by storage_path) into actual_paths
    from public.catalog_images where id = p_image_id or parent_id = p_image_id;
  if actual_paths is distinct from array(select path from unnest(p_expected_paths) as path order by path) then
    raise exception using errcode = 'PT409', message = 'image_changed';
  end if;
  insert into public.catalog_image_archive (id, deleted_with, image)
    select i.id, p_image_id, to_jsonb(i) - 'cover_id' from public.catalog_images as i
      where i.id = p_image_id or i.parent_id = p_image_id;
  delete from public.catalog_images where parent_id = p_image_id;
  delete from public.catalog_images where id = p_image_id;
end;
$$;
revoke all on function public.archive_catalog_image(uuid, text[]) from public, anon, authenticated;
grant execute on function public.archive_catalog_image(uuid, text[]) to service_role;

notify pgrst, 'reload schema';

commit;
