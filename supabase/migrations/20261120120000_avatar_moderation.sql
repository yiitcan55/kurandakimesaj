-- Profil resmi moderasyonu (Apple Guideline 1.2) — `feed_posts` kapısının
-- profil resmi karşılığı. Kapı UI'da DEĞİL veritabanında zorlanır.
--
-- Akış: istemci resmi `avatars/<uid>/avatar_<ms>.<ext>`'e yükler →
-- `avatar_submissions`'a (kullanıcı başına tek satır) yazar → yönetici
-- `moderate_avatar` ile onaylar (→ `profiles.avatar_url`) ya da reddeder.
-- Onaylanana kadar resim yalnız sahibine ve yöneticiye görünür.
--
-- Neden `profiles.avatar_pending_url` kolonu DEĞİL: `profiles_select_all`
-- herkese okuma veriyor; bekleyen resmin adresi herkese açık olurdu.

-- ─────────────────────────────────────────────────────────────────────────
-- 1) Kullanıcı `avatar_url`'e artık DOĞRUDAN yazamaz (kuyruk atlatılamasın).
--    20260725120000_moderation_queue.sql'deki kolon listesinden çıkarılıyor.
revoke update on public.profiles from authenticated, anon;
grant update (username, display_name, bio) on public.profiles to authenticated;

-- ─────────────────────────────────────────────────────────────────────────
-- 2) Onaydan sonra baytlar değiştirilemesin (storage_hardening K1'in avatar
--    karşılığı): sil + aynı yola yeniden yükle / üzerine yaz yolu kapanır.
--    Yollar zaman damgalı olduğu için istemcinin güncelleme/silmeye ihtiyacı yok.
drop policy if exists "avatars_update_own" on storage.objects;
drop policy if exists "avatars_delete_own" on storage.objects;

-- Liste API'si ile tüm avatar klasörlerinin keşfi (post_media_read Y1 ile aynı).
-- Public bucket'ta `/object/public/...` RLS'e bakmaz; bu yalnız keşfi kapatır.
drop policy if exists "avatars_read" on storage.objects;
create policy "avatars_read" on storage.objects
  for select using (
    bucket_id = 'avatars'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or exists (
        select 1 from public.profiles p
        where p.id = (select auth.uid()) and p.is_admin
      )
    )
  );

-- ─────────────────────────────────────────────────────────────────────────
-- 3) Gönderilen resim yalnız bu projenin `avatars/<sahip>/` klasörünü
--    gösterebilir (is_own_post_media ile aynı kalıp; ref projeye sabit).
--    Dosya adı tam olarak istemcinin ürettiği biçim: `avatar_<ms>.(jpg|png)` —
--    `?`, `#`, `%2F` gibi kaçamaklar reddedilir.
create or replace function public.is_own_avatar(url text, owner uuid)
returns boolean
language sql
immutable
as $$
  select url ~ ('^https://uytqxgcbohdlwwxemgyy\.supabase\.co'
                || '/storage/v1/object/public/avatars/'
                || owner::text || '/avatar_[0-9]+\.(jpg|png)$');
$$;

-- Satır INSERT yolu da avatar_url taşıyamasın (bugün ulaşılamaz: profil
-- satırını handle_new_user açar; savunma derinliği — moderation_queue'daki
-- is_admin/is_pro kilidiyle aynı gerekçe).
drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert with check (
    (select auth.uid()) = id and is_admin = false and is_pro = false
    and avatar_url is null
  );

create table if not exists public.avatar_submissions (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  url        text not null,
  created_at timestamptz not null default now(),
  constraint avatar_submissions_own_url check (public.is_own_avatar(url, user_id))
);

alter table public.avatar_submissions enable row level security;

drop policy if exists "avatar_sub_select" on public.avatar_submissions;
create policy "avatar_sub_select" on public.avatar_submissions
  for select using (
    (select auth.uid()) = user_id
    or exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid()) and p.is_admin
    )
  );

drop policy if exists "avatar_sub_insert_own" on public.avatar_submissions;
create policy "avatar_sub_insert_own" on public.avatar_submissions
  for insert with check ((select auth.uid()) = user_id);

-- Yeni resim gönderen kullanıcı kendi bekleyen satırını değiştirir (upsert).
drop policy if exists "avatar_sub_update_own" on public.avatar_submissions;
create policy "avatar_sub_update_own" on public.avatar_submissions
  for update using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- created_at istemciden ALINMAZ (kuyrukta öne geçilemesin); her gönderimde
-- sunucu saati yazılır.
create or replace function public.avatar_submissions_touch()
returns trigger language plpgsql as $$
begin
  new.created_at := now();
  return new;
end; $$;

drop trigger if exists avatar_submissions_touch on public.avatar_submissions;
create trigger avatar_submissions_touch
  before insert or update on public.avatar_submissions
  for each row execute function public.avatar_submissions_touch();

-- ─────────────────────────────────────────────────────────────────────────
-- 4) Yönetici kararı. security definer: `avatar_url` kolon yetkisi kimseye
--    verilmediği için tek yazım yolu budur; yetki kontrolü fonksiyonun içinde.
--
--    `expected_url`: yöneticinin EKRANDA GÖRDÜĞÜ adres. Kullanıcı arada yeni
--    resim gönderdiyse (upsert) karar reddedilir — görülmemiş resim onaylanmaz.
--    Onayda nesnenin bucket'ta GERÇEKTEN var olması şart: aksi halde kullanıcı
--    henüz olmayan bir yolu onaylatıp baytları SONRADAN yükleyebilirdi
--    (insert politikası boş isme yazmaya izin verir).
create or replace function public.moderate_avatar(
  target uuid,
  expected_url text,
  approve boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  caller_is_admin boolean;
  pending text;
  object_name text;
begin
  select coalesce(p.is_admin, false) into caller_is_admin
    from public.profiles p where p.id = (select auth.uid());
  -- `into` eşleşme yoksa NULL bırakır (bkz. feed_posts_moderation_guard).
  if not coalesce(caller_is_admin, false) then
    raise exception 'Profil resmini yalnızca yönetici onaylayabilir.'
      using errcode = '42501';
  end if;

  select s.url into pending
    from public.avatar_submissions s
    where s.user_id = target
    for update;
  if pending is null then
    raise exception 'Bekleyen profil resmi bulunamadı.' using errcode = 'P0002';
  end if;
  if pending is distinct from expected_url then
    raise exception 'Kullanıcı bu arada yeni bir resim gönderdi; listeyi yenileyin.'
      using errcode = '40001';
  end if;

  if approve then
    -- `.../object/public/avatars/<name>` → storage.objects.name
    object_name := substring(pending from '/object/public/avatars/(.+)$');
    if not exists (
      select 1 from storage.objects o
      where o.bucket_id = 'avatars' and o.name = object_name
    ) then
      raise exception 'Resim dosyası bulunamadı; onaylanamaz.' using errcode = 'P0002';
    end if;
    update public.profiles set avatar_url = pending where id = target;
  end if;

  delete from public.avatar_submissions where user_id = target;
end; $$;

revoke all on function public.moderate_avatar(uuid, text, boolean) from public, anon;
grant execute on function public.moderate_avatar(uuid, text, boolean) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────
-- 5) Göç öncesi moderasyonsuz yüklenmiş avatarlar kuyruğa alınır; biçime
--    uyan adresler onaya düşer. Bu göçe kadar hiçbir avatar onaydan
--    geçmediği için, kalıba uysun uymasın TÜM `avatar_url`'ler yayından kalkar
--    (kalıba uymayan bir adres kuyruğa giremez ama canlı da kalmamalı).
--    DÜRÜST SINIR: public bucket'taki eski dosyalar adresini bilen için hâlâ
--    erişilebilir; yalnız uygulamada gösterilmez.
insert into public.avatar_submissions (user_id, url)
select id, avatar_url from public.profiles
where avatar_url is not null and public.is_own_avatar(avatar_url, id)
on conflict (user_id) do nothing;

update public.profiles set avatar_url = null where avatar_url is not null;
