-- REELS ETİKETLER + KEŞFET (2026-11-21).
--
-- * reel_tags      : hazır etiket listesi (panelden yönetilir, herkes okur).
-- * feed_posts.tags: gönderi başına 1–3 etiket (eski gönderiler '{}', nötr).
-- * reel_views     : izleme süresi / tamamlanma (ilgi sinyali).
-- * my_tag_affinity(): beğeni + yorum + kayıt + izleme → etiket ilgi puanı.
--
-- İstemci: lib/data/explore.dart, lib/domain/explore_ranking.dart.
--
-- DOKUNULMAYANLAR: feed_posts_moderation_guard ve feed_posts_meal_cues_lock
-- gövdeleri. Etiket kuralları AYRI trigger'da (feed_posts_tags_guard);
-- yönetici olmayanın etiket değişikliği gönderiyi yeniden incelemeye düşürür
-- (topic ile aynı davranış).
--
-- YAYIN SIRASI: etiket zorunluluğu `app_settings.explore.require_tags` ile
-- açılır (varsayılan false). Etiket gönderen sürüm mağazalara yayıldıktan
-- sonra panelden true yapılır; eski sürümler o zamana dek paylaşabilir.

-- ════════════════════════════════════════════════════════════════════════════
-- 1. ETİKET LİSTESİ
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.reel_tags (
  slug   text primary key check (slug ~ '^[a-z0-9-]{1,32}$'),
  label  text not null check (length(label) between 1 and 40),
  sort   int  not null default 0,
  active boolean not null default true
);

alter table public.reel_tags enable row level security;
drop policy if exists "Herkes okuyabilir" on public.reel_tags;
create policy "Herkes okuyabilir" on public.reel_tags for select using (true);
grant select on public.reel_tags to anon, authenticated;

-- Dart aynası: lib/data/explore.dart kFallbackReelTags (çevrimdışı/test).
insert into public.reel_tags (slug, label, sort) values
  ('sabir',             'Sabır',               10),
  ('tevekkul',          'Tevekkül',            20),
  ('sukur',             'Şükür',               30),
  ('umut',              'Umut',                40),
  ('huzur',             'Huzur',               50),
  ('dua',               'Dua',                 60),
  ('merhamet',          'Merhamet',            70),
  ('adalet',            'Adalet',              80),
  ('af',                'Af ve Bağışlama',     90),
  ('anne-baba',         'Anne-Babaya İyilik', 100),
  ('ilim',              'İlim',               110),
  ('korku-kaygi',       'Korku & Kaygı',      120),
  ('tilavet',           'Tilavet',            130),
  ('meal',              'Meal',               140),
  ('tefsir',            'Tefsir',             150),
  ('kissa',             'Kıssa',              160),
  ('namaz',             'Namaz',              170),
  ('olum-ahiret',       'Ölüm & Ahiret',      180),
  ('aile',              'Aile',               190),
  ('genclik',           'Gençlik',            200),
  ('peygamber-sevgisi', 'Peygamber Sevgisi',  210)
on conflict (slug) do nothing;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. GÖNDERİ ETİKETLERİ
-- ════════════════════════════════════════════════════════════════════════════
alter table public.feed_posts
  add column if not exists tags text[] not null default '{}';

create index if not exists feed_posts_tags_idx
  on public.feed_posts using gin (tags);

create or replace function public.feed_posts_tags_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid := (select auth.uid());
  caller_is_admin boolean;
begin
  -- Etiketlere dokunmayan güncelleme (beğeni sayacı, onay vb.) serbest.
  if tg_op = 'UPDATE' and new.tags is not distinct from old.tags then
    return new;
  end if;

  if new.tags is null then
    new.tags := '{}';
  end if;
  if cardinality(new.tags) > 3 then
    raise exception 'En fazla 3 etiket seçilebilir.' using errcode = '23514';
  end if;
  if cardinality(new.tags) <> (select count(distinct t) from unnest(new.tags) t) then
    raise exception 'Aynı etiket iki kez seçilemez.' using errcode = '23514';
  end if;
  if exists (select 1 from unnest(new.tags) t
             where not exists (select 1 from public.reel_tags r
                               where r.slug = t and r.active)) then
    raise exception 'Geçersiz etiket.' using errcode = '23514';
  end if;

  -- service_role / sunucu tarafı (bkz. feed_posts_moderation_guard).
  if caller is null then
    return new;
  end if;

  select coalesce(p.is_admin, false) into caller_is_admin
    from public.profiles p where p.id = caller;
  -- SİLME: profiles satırı yoksa `into` değişkeni NULL bırakır.
  caller_is_admin := coalesce(caller_is_admin, false);

  if tg_op = 'INSERT' then
    -- Zorunluluk uzaktan açılır (app_settings.explore.require_tags): etiket
    -- göndermeyen ESKİ sürümler, yeni sürüm yayılana dek paylaşabilsin.
    if cardinality(new.tags) < 1
       and coalesce((select (s.value->>'require_tags')::boolean
                       from public.app_settings s where s.key = 'explore'),
                    false) then
      raise exception 'En az 1 etiket seçmelisin.' using errcode = '23514';
    end if;
  elsif not caller_is_admin then
    -- Yazar onaylı gönderinin etiketini değiştirirse yeniden incelemeye.
    -- (moderation_guard bu trigger'dan ÖNCE çalışır — alfabetik sıra — ve
    -- status değişikliğini istemcinin gönderdiği değerde denetler.)
    new.status := 'pending';
  end if;
  return new;
end;
$$;

-- Ad bilerek "zz": BEFORE trigger'lar ad sırasıyla çalışır; moderation
-- guard'dan SONRA çalışmalı (status'u yalnız pending'e çekebilir).
drop trigger if exists feed_posts_zz_tags_guard on public.feed_posts;
create trigger feed_posts_zz_tags_guard
  before insert or update on public.feed_posts
  for each row execute function public.feed_posts_tags_guard();

-- ════════════════════════════════════════════════════════════════════════════
-- 3. İZLEME SİNYALİ
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.reel_views (
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  post_id    uuid not null references public.feed_posts(id) on delete cascade,
  watch_sec  real not null default 0 check (watch_sec >= 0),
  completion real not null default 0 check (completion >= 0),
  views      int  not null default 1 check (views >= 1),
  last_at    timestamptz not null default now(),
  primary key (user_id, post_id)
);

create index if not exists reel_views_user_last_idx
  on public.reel_views (user_id, last_at desc);

alter table public.reel_views enable row level security;
drop policy if exists "Kendi izlemelerini yönetir" on public.reel_views;
create policy "Kendi izlemelerini yönetir" on public.reel_views
  for all using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- İzleme kaydı: süre birikir, tamamlanma oranının en büyüğü tutulur.
-- security invoker → RLS geçerli (yalnız kendi satırı).
create or replace function public.record_reel_view(
  p_post uuid, p_watch real, p_duration real
)
returns void
language sql
security invoker
set search_path = public
as $$
  insert into public.reel_views as v (user_id, post_id, watch_sec, completion)
  values (
    auth.uid(),
    p_post,
    least(greatest(coalesce(p_watch, 0), 0), 3600),
    case when coalesce(p_duration, 0) > 0
         then least(greatest(coalesce(p_watch, 0), 0) / p_duration, 10)
         else 0 end
  )
  on conflict (user_id, post_id) do update set
    watch_sec  = least(v.watch_sec + excluded.watch_sec, 86400),
    completion = greatest(v.completion, excluded.completion),
    views      = v.views + 1,
    last_at    = now();
$$;

revoke all on function public.record_reel_view(uuid, real, real) from public, anon;
grant execute on function public.record_reel_view(uuid, real, real) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. İLGİ PUANI (son 60 gün, 30 günlük çürüme)
-- ════════════════════════════════════════════════════════════════════════════
-- beğeni +3 · yorum +4 · kayıt +3 · izleme min(tamamlanma, 2)
-- hızlı geçme (< 2 sn ve < %20) −0.5 · puan gönderinin etiketlerine eşit bölünür
-- Kendi gönderileri sayılmaz. security invoker → feed_posts RLS'i geçerli.
create or replace function public.my_tag_affinity()
returns table (tag text, score double precision)
language sql
stable
security invoker
set search_path = public
as $$
  with events as (
    select l.post_id, 3.0::float8 as w, l.created_at as at
      from public.likes l where l.user_id = auth.uid()
    union all
    select c.post_id, 4.0, c.created_at
      from public.comments c where c.user_id = auth.uid()
    union all
    select s.post_id, 3.0, s.created_at
      from public.saved_reels s where s.user_id = auth.uid()
    union all
    select v.post_id,
           case when v.watch_sec < 2 and v.completion < 0.2 then -0.5
                else least(v.completion, 2)::float8 end,
           v.last_at
      from public.reel_views v where v.user_id = auth.uid()
  )
  select t.tag,
         sum(e.w
             * exp(-extract(epoch from (now() - e.at)) / 86400.0 / 30)
             / cardinality(p.tags))
    from events e
    join public.feed_posts p on p.id = e.post_id
    cross join lateral unnest(p.tags) as t(tag)
   where e.at > now() - interval '60 days'
     and cardinality(p.tags) > 0
     and p.author_id <> auth.uid()
   group by t.tag;
$$;

revoke all on function public.my_tag_affinity() from public, anon;

-- my_tag_affinity kullanıcı başına tarar; likes PK (post_id, user_id) ve
-- comments (post_id, created_at) bu sorguya hizmet etmez.
create index if not exists likes_user_created_idx
  on public.likes (user_id, created_at desc);
create index if not exists comments_user_created_idx
  on public.comments (user_id, created_at desc);
grant execute on function public.my_tag_affinity() to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- 5. UZAKTAN AYAR
-- ════════════════════════════════════════════════════════════════════════════
insert into public.app_settings (key, value)
values ('explore', '{"personal_ratio": 0.7, "candidates": 150, "seen_days": 3, "require_tags": false}')
on conflict (key) do nothing;
