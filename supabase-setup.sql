-- =====================================================================
-- موقع «قبيلة بريهة» : إعداد قاعدة البيانات في Supabase
-- الصق الملف كاملاً في SQL Editor ثم اضغط Run
-- يمكن تشغيله أكثر من مرة دون حذف البيانات
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1) المشرفون
-- ---------------------------------------------------------------------
create table if not exists public.admins (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.admins a where a.user_id = auth.uid());
$$;

-- ---------------------------------------------------------------------
-- 2) العشائر
-- ---------------------------------------------------------------------
create table if not exists public.clans (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique,
  description text,
  sheikh_name text,
  area        text,
  image_url   text,
  sort_order  integer not null default 0,
  is_published boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 3) الأخبار والمنشورات
-- ---------------------------------------------------------------------
create table if not exists public.posts (
  id           uuid primary key default gen_random_uuid(),
  type         text not null default 'news' check (type in ('news','post')),
  title        text not null,
  content      text,
  image_url    text,
  video_url    text,
  clan_id      uuid references public.clans(id) on delete set null,
  is_pinned    boolean not null default false,
  is_published boolean not null default true,
  published_at timestamptz not null default now(),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 4) الألبومات والصور (والفيديو)
-- ---------------------------------------------------------------------
create table if not exists public.albums (
  id           uuid primary key default gen_random_uuid(),
  title        text not null,
  description  text,
  cover_url    text,
  is_published boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table if not exists public.photos (
  id           uuid primary key default gen_random_uuid(),
  album_id     uuid references public.albums(id) on delete cascade,
  media_type   text not null default 'image' check (media_type in ('image','video')),
  url          text not null,
  storage_path text,
  caption      text,
  sort_order   integer not null default 0,
  is_published boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 5) المناسبات والوفيات
-- ---------------------------------------------------------------------
create table if not exists public.events (
  id           uuid primary key default gen_random_uuid(),
  type         text not null default 'occasion' check (type in ('occasion','death')),
  title        text not null,
  person_name  text,
  details      text,
  location     text,
  event_date   date,
  image_url    text,
  clan_id      uuid references public.clans(id) on delete set null,
  is_published boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 6) القصص والتاريخ
-- ---------------------------------------------------------------------
create table if not exists public.stories (
  id           uuid primary key default gen_random_uuid(),
  category     text not null default 'story' check (category in ('story','history')),
  title        text not null,
  content      text not null,
  source       text,
  narrator     text,
  image_url    text,
  clan_id      uuid references public.clans(id) on delete set null,
  sort_order   integer not null default 0,
  is_published boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 7) إعدادات الموقع وروابط التواصل (صف واحد فقط)
-- ---------------------------------------------------------------------
create table if not exists public.site_settings (
  id            integer primary key default 1 check (id = 1),
  site_name     text not null default 'قبيلة بريهة',
  description   text,
  logo_url      text,
  facebook_url  text,
  tiktok_url    text,
  instagram_url text,
  youtube_url   text,
  telegram_url  text,
  whatsapp      text,
  phone         text,
  email         text,
  updated_at    timestamptz not null default now()
);

insert into public.site_settings (id, site_name, facebook_url, tiktok_url, instagram_url)
values (
  1,
  'قبيلة بريهة',
  'https://www.facebook.com/star.brah',
  'https://tiktok.com/@bariha20star',
  'https://www.instagram.com/bariha_star'
)
on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- 8) الفهارس
-- ---------------------------------------------------------------------
create index if not exists posts_date_idx    on public.posts (published_at desc);
create index if not exists photos_album_idx  on public.photos (album_id, sort_order);
create index if not exists events_date_idx   on public.events (type, event_date desc);
create index if not exists stories_order_idx on public.stories (category, sort_order);

-- ---------------------------------------------------------------------
-- 9) تحديث updated_at تلقائياً
-- ---------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array['clans','posts','albums','photos','events','stories','site_settings']
  loop
    execute format('drop trigger if exists set_updated_at on public.%I', t);
    execute format(
      'create trigger set_updated_at before update on public.%I
       for each row execute function public.set_updated_at()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 10) الصلاحيات: الزائر يقرأ فقط، والمشرف يعدّل
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['clans','posts','albums','photos','events','stories','site_settings']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);

    execute format('drop policy if exists "public_read" on public.%I', t);
    execute format('drop policy if exists "admin_all" on public.%I', t);
    execute format(
      'create policy "admin_all" on public.%I for all to authenticated
       using (public.is_admin()) with check (public.is_admin())', t);
  end loop;

  -- الزوار يرون المحتوى المنشور فقط
  foreach t in array array['clans','posts','albums','events','stories']
  loop
    execute format(
      'create policy "public_read" on public.%I for select to anon, authenticated
       using (is_published)', t);
  end loop;
end $$;

-- صور الألبوم المخفي تبقى مخفية
create policy "public_read" on public.photos
  for select to anon, authenticated
  using (
    is_published and (
      album_id is null
      or exists (select 1 from public.albums a
                 where a.id = album_id and a.is_published)
    )
  );

create policy "public_read" on public.site_settings
  for select to anon, authenticated
  using (true);

-- جدول المشرفين: لا يمكن تعديله من الموقع إطلاقاً
alter table public.admins enable row level security;
revoke all on public.admins from anon, authenticated;
grant all on public.admins to service_role;

revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 11) تخزين الصور والفيديو (Storage)
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'media',
  'media',
  true,
  52428800,  -- 50 ميغابايت للملف الواحد
  array['image/jpeg','image/png','image/webp','image/gif','video/mp4','video/webm','video/quicktime']
)
on conflict (id) do update
set public             = excluded.public,
    file_size_limit    = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- الحاوية عامة: الزوار يشاهدون الملفات عبر روابطها
drop policy if exists "media_admin_select" on storage.objects;
drop policy if exists "media_admin_insert" on storage.objects;
drop policy if exists "media_admin_update" on storage.objects;
drop policy if exists "media_admin_delete" on storage.objects;

create policy "media_admin_select" on storage.objects
  for select to authenticated
  using (bucket_id = 'media' and public.is_admin());

create policy "media_admin_insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'media' and public.is_admin());

create policy "media_admin_update" on storage.objects
  for update to authenticated
  using (bucket_id = 'media' and public.is_admin())
  with check (bucket_id = 'media' and public.is_admin());

create policy "media_admin_delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'media' and public.is_admin());

commit;

-- =====================================================================
-- خطوة أخيرة: تعيين المشرف
-- 1) من Authentication > Users أنشئ مستخدماً ببريدك وكلمة مرور
-- 2) ضع بريدك مكان البريد أدناه، واحذف "--" ثم شغّل السطرين وحدهما
-- =====================================================================
-- insert into public.admins (user_id)
-- select id from auth.users where email = 'your-email@example.com' on conflict do nothing;
