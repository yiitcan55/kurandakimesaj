-- VIDEO EDIT — süre, tilavet, meal görünürlüğü ve kart stili (2026-11-19).
--
-- K1 geçerli: gerçek video render YOK. Reels oynatıcısı arka planı (PNG ya da
-- kullanıcı videosu), sesi (Alafasy tilaveti `meal_cues`'tan istemcide
-- türetilir, ya da küratörlü `audio_track_id`) ve zaman kodlu meal metnini
-- üst üste kurar.
--
--   duration_sec  numeric  — gönderinin süresi (5..600 sn)
--   recitation    text     — null | 'alafasy' (ses URL'i TAŞIMAZ; yalnız kâri)
--   meal_overlay  boolean  — meal video üzerinde gösterilsin mi
--   card_style    jsonb    — {"font","color","size","pos"}; serbest metin yok
--
-- DOKUNULMAYANLAR: `feed_posts_moderation_guard` (yeniden tanımlanmadı),
-- RLS politikaları, `is_own_post_media`. Yeni kolonlar `meal_cues` için
-- kurulan AYRI "yayından sonra değişmez" kilidine eklenir (aşağıda §4) —
-- moderatörün onayladığı ses/görünüm onaydan sonra değiştirilemez.

-- ════════════════════════════════════════════════════════════════════════════
-- 1. KOLONLAR
-- ════════════════════════════════════════════════════════════════════════════
alter table public.feed_posts
  add column if not exists duration_sec numeric,
  add column if not exists recitation text,
  add column if not exists meal_overlay boolean,
  add column if not exists card_style jsonb;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. KART STİLİ DOĞRULAMASI — bozuk girdi istisna atmaz, false döner
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.is_valid_card_style(c jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select case
    when c is null or jsonb_typeof(c) <> 'object' then false
    when (select count(*) from jsonb_object_keys(c)) <> 4 then false
    when not (c ?& array['font', 'color', 'size', 'pos']) then false
    when jsonb_typeof(c -> 'font')  <> 'string'
      or jsonb_typeof(c -> 'color') <> 'number'
      or jsonb_typeof(c -> 'size')  <> 'number'
      or jsonb_typeof(c -> 'pos')   <> 'string' then false
    else
      (c ->> 'font') in (
        'DM Sans','Inter','Poppins','Montserrat','Raleway','Nunito','Lato',
        'Open Sans','Josefin Sans','Quicksand','Work Sans',
        'Cormorant Garamond','Playfair Display','Lora','Merriweather',
        'EB Garamond','Libre Baskerville','Crimson Pro','Cinzel','Alegreya',
        'Spectral','Dancing Script','Great Vibes','Pacifico','Caveat',
        'Satisfy','Sacramento','Parisienne','Bebas Neue','Oswald',
        'Abril Fatface','Comfortaa')
      and (c ->> 'color')::numeric = trunc((c ->> 'color')::numeric)
      and (c ->> 'color')::numeric between 0 and 4294967295
      and (c ->> 'size')::numeric between 12 and 60
      and (c ->> 'pos') in ('top', 'center', 'bottom')
  end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- 3. KISITLAR (idempotent)
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_duration_check') then
    alter table public.feed_posts add constraint feed_posts_duration_check
      check (duration_sec is null or duration_sec between 5 and 600);
  end if;

  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_recitation_check') then
    -- Tilavet ancak hangi ayetlerin okunacağını söyleyen cue'larla anlamlı.
    alter table public.feed_posts add constraint feed_posts_recitation_check
      check (recitation is null
             or (recitation = 'alafasy' and meal_cues is not null));
  end if;

  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_card_style_check') then
    alter table public.feed_posts add constraint feed_posts_card_style_check
      check (card_style is null or public.is_valid_card_style(card_style));
  end if;
end $$;

-- `meal_cues` artık sessiz/tilavetli AYET KARTINDA (kind='still') da olabilir.
alter table public.feed_posts drop constraint if exists feed_posts_meal_cues_check;
alter table public.feed_posts add constraint feed_posts_meal_cues_check
  check (meal_cues is null
         or (kind in ('video', 'still') and public.is_valid_meal_cues(meal_cues)));

-- ════════════════════════════════════════════════════════════════════════════
-- 4. "BİR KEZ YAZILIR" KİLİDİ — meal_cues kilidi yeni kolonları da kapsar
-- ════════════════════════════════════════════════════════════════════════════
-- Moderasyon guard'ı DEĞİL; 20261003120000_meal_cues.sql'deki ayrı fonksiyon
-- genişletilir (trigger aynı, yeniden bağlanmasına gerek yok).
create or replace function public.feed_posts_meal_cues_lock()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if (select auth.uid()) is not null
     and (new.meal_cues is distinct from old.meal_cues
          or new.meal_cue_style is distinct from old.meal_cue_style
          or new.duration_sec is distinct from old.duration_sec
          or new.recitation is distinct from old.recitation
          or new.meal_overlay is distinct from old.meal_overlay
          or new.card_style is distinct from old.card_style) then
    raise exception 'Yayınlanan gönderinin sesi ve görünümü değiştirilemez.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

-- DOĞRULAMA SONDALARI (kullanıcı oturumunda, yorum):
--   -- 1) whitelist dışı font → 23514
--   insert into feed_posts (author_id, kind, card_style)
--   values (auth.uid(), 'still',
--     '{"font":"Comic Sans","color":4294967295,"size":22,"pos":"center"}');
--   -- 2) cue'suz tilavet → 23514
--   insert into feed_posts (author_id, kind, recitation)
--   values (auth.uid(), 'still', 'alafasy');
--   -- 3) yayın sonrası card_style değişikliği → 42501
