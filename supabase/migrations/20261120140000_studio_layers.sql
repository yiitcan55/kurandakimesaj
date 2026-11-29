-- VIDEO EDIT KATMANLARI (2026-11-20) — `feed_posts.layers jsonb`.
--
-- K1 geçerli: gerçek video render YOK. Katmanlar veri olarak saklanır; Reels
-- oynatıcısı her katmanı zamanına göre arka planın üstüne çizer. Dart aynası:
-- lib/domain/studio_layers.dart (`StudioLayer.fromJson` + `validateLayers`) —
-- kurallar birlikte değişmeli.
--
-- Katman öğesi (sıra = z-sırası, son öğe en üstte):
--   ortak : t, id, s, e, x, y, sc, r, o
--   txt   : tx (1..300), f (font listesi), c, sz (12..60), w (0.1..1)
--   ayah  : su (1..114), a (1..286), m (ar|meal|both), f, c, sz, w
--           — AYET METNİ SAKLANMAZ; istemci yerel veriden çözer.
--   img   : u (yalnız yazarın kendi post-media .png adresi), ar (0.2..5)
--   stk   : k (^[a-z0-9_]{1,32}$ — uygulama içi çıkartma anahtarı)
--   box   : c, bw, bh (0.02..1), rad (0..48)
--
-- DOKUNULMAYANLAR: `feed_posts_moderation_guard` (yeniden tanımlanmadı), RLS.
-- `layers` mevcut "bir kez yazılır" kilidine eklenir (§4): yönetici neyi
-- onayladıysa yayında o kalır. Serbest yazı ve görseller yönetici kartında
-- tam metin/küçük resim olarak gösterilir (moderation_screen.dart).

-- ════════════════════════════════════════════════════════════════════════════
-- 1. KOLON
-- ════════════════════════════════════════════════════════════════════════════
alter table public.feed_posts add column if not exists layers jsonb;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. DOĞRULAMA — bozuk girdi istisna atmaz, false döner
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.is_valid_studio_layers(
  l jsonb, dur numeric, owner uuid
)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  item jsonb;
  t text;
  keys text[];
  ids text[] := '{}';
  img_count int := 0;
  common text[] := array['t','id','s','e','x','y','sc','r','o'];
begin
  if l is null or jsonb_typeof(l) <> 'array' then return false; end if;
  if jsonb_array_length(l) not between 1 and 30 then return false; end if;
  -- Boyut sınırı ayrıca gerekmez: 30 öğe × sabit anahtar kümesi × ≤300
  -- karakter ≈ 15 KB üst sınır (pg_column_size immutable değil, kullanılmadı).
  if dur is null or owner is null then return false; end if;

  for item in select * from jsonb_array_elements(l) loop
    if jsonb_typeof(item) <> 'object' then return false; end if;
    t := item ->> 't';
    keys := case t
      when 'txt'  then common || array['tx','f','c','sz','w']
      when 'ayah' then common || array['su','a','m','f','c','sz','w']
      when 'img'  then common || array['u','ar']
      when 'stk'  then common || array['k']
      when 'box'  then common || array['c','bw','bh','rad']
      else null end;
    if keys is null then return false; end if;
    -- TAM anahtar kümesi: fazlası da eksiği de reddedilir.
    if (select count(*) from jsonb_object_keys(item)) <> cardinality(keys)
       or not (item ?& keys) then
      return false;
    end if;

    -- Ortak alanlar.
    if jsonb_typeof(item -> 'id') <> 'string'
       or (item ->> 'id') !~ '^[A-Za-z0-9_-]{1,16}$'
       or (item ->> 'id') = any(ids) then
      return false;
    end if;
    ids := ids || (item ->> 'id');
    if jsonb_typeof(item -> 's') <> 'number' or jsonb_typeof(item -> 'e') <> 'number'
       or jsonb_typeof(item -> 'x') <> 'number' or jsonb_typeof(item -> 'y') <> 'number'
       or jsonb_typeof(item -> 'sc') <> 'number' or jsonb_typeof(item -> 'r') <> 'number'
       or jsonb_typeof(item -> 'o') <> 'number' then
      return false;
    end if;
    if not ((item ->> 's')::numeric >= 0
            and (item ->> 'e')::numeric > (item ->> 's')::numeric
            and (item ->> 'e')::numeric <= dur
            and (item ->> 'x')::numeric between 0 and 1
            and (item ->> 'y')::numeric between 0 and 1
            and (item ->> 'sc')::numeric between 0.2 and 5
            and (item ->> 'r')::numeric between -3.1426 and 3.1426
            and (item ->> 'o')::numeric between 0.1 and 1) then
      return false;
    end if;

    -- Renk (txt/ayah/box).
    if t in ('txt','ayah','box') then
      if jsonb_typeof(item -> 'c') <> 'number'
         or (item ->> 'c')::numeric <> trunc((item ->> 'c')::numeric)
         or (item ->> 'c')::numeric not between 0 and 4294967295 then
        return false;
      end if;
    end if;

    -- Yazı biçimi (txt/ayah).
    if t in ('txt','ayah') then
      if jsonb_typeof(item -> 'f') <> 'string'
         or jsonb_typeof(item -> 'sz') <> 'number'
         or jsonb_typeof(item -> 'w') <> 'number'
         or (item ->> 'f') not in (
           'DM Sans','Inter','Poppins','Montserrat','Raleway','Nunito','Lato',
           'Open Sans','Josefin Sans','Quicksand','Work Sans',
           'Cormorant Garamond','Playfair Display','Lora','Merriweather',
           'EB Garamond','Libre Baskerville','Crimson Pro','Cinzel','Alegreya',
           'Spectral','Dancing Script','Great Vibes','Pacifico','Caveat',
           'Satisfy','Sacramento','Parisienne','Bebas Neue','Oswald',
           'Abril Fatface','Comfortaa')
         or (item ->> 'sz')::numeric not between 12 and 60
         or (item ->> 'w')::numeric not between 0.1 and 1 then
        return false;
      end if;
    end if;

    if t = 'txt' then
      if jsonb_typeof(item -> 'tx') <> 'string'
         or length(btrim(item ->> 'tx')) = 0
         or length(item ->> 'tx') > 300 then
        return false;
      end if;
    elsif t = 'ayah' then
      if jsonb_typeof(item -> 'su') <> 'number' or jsonb_typeof(item -> 'a') <> 'number'
         or (item ->> 'su')::numeric <> trunc((item ->> 'su')::numeric)
         or (item ->> 'a')::numeric <> trunc((item ->> 'a')::numeric)
         or (item ->> 'su')::numeric not between 1 and 114
         or (item ->> 'a')::numeric not between 1 and 286
         or (item ->> 'm') is null or (item ->> 'm') not in ('ar','meal','both') then
        return false;
      end if;
    elsif t = 'img' then
      img_count := img_count + 1;
      if img_count > 6
         or jsonb_typeof(item -> 'u') <> 'string'
         or (item ->> 'u') = ''
         -- Yalnız yazarın kendi post-media GÖRSELİ (proje ref'ine sabit;
         -- NULL'a karşı coalesce — NULL "geçerli" sayılmasın).
         or not coalesce(public.is_own_post_media(item ->> 'u', owner), false)
         or (item ->> 'u') !~ '\.png$'
         or jsonb_typeof(item -> 'ar') <> 'number'
         or (item ->> 'ar')::numeric not between 0.2 and 5 then
        return false;
      end if;
    elsif t = 'stk' then
      if jsonb_typeof(item -> 'k') <> 'string'
         or (item ->> 'k') !~ '^[a-z0-9_]{1,32}$' then
        return false;
      end if;
    elsif t = 'box' then
      if jsonb_typeof(item -> 'bw') <> 'number' or jsonb_typeof(item -> 'bh') <> 'number'
         or jsonb_typeof(item -> 'rad') <> 'number'
         or (item ->> 'bw')::numeric not between 0.02 and 1
         or (item ->> 'bh')::numeric not between 0.02 and 1
         or (item ->> 'rad')::numeric not between 0 and 48 then
        return false;
      end if;
    end if;
  end loop;
  return true;
exception when others then
  -- Tip dönüşümü vb. her beklenmedik durum: geçersiz say, istisna atma.
  return false;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- 3. KISIT (idempotent)
-- ════════════════════════════════════════════════════════════════════════════
do $$
begin
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_layers_check') then
    alter table public.feed_posts add constraint feed_posts_layers_check
      check (layers is null
             or (duration_sec is not null
                 and public.is_valid_studio_layers(layers, duration_sec, author_id)));
  end if;
end $$;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. "BİR KEZ YAZILIR" KİLİDİ — layers da kapsanır
-- ════════════════════════════════════════════════════════════════════════════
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
          or new.card_style is distinct from old.card_style
          or new.layers is distinct from old.layers) then
    raise exception 'Yayınlanan gönderinin sesi ve görünümü değiştirilemez.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

-- DOĞRULAMA SONDALARI (kullanıcı oturumunda, yorum):
--   -- 1) liste dışı font → 23514
--   insert into feed_posts (author_id, kind, duration_sec, layers) values
--     (auth.uid(), 'still', 10, '[{"t":"txt","id":"a","s":0,"e":5,"x":0.5,
--      "y":0.5,"sc":1,"r":0,"o":1,"tx":"Merhaba","f":"Comic Sans",
--      "c":4294967295,"sz":24,"w":0.8}]');
--   -- 2) başka kullanıcının görseli → 23514 (is_own_post_media)
--   -- 3) süre dışı katman (e > duration_sec) → 23514
--   -- 4) yayın sonrası layers değişikliği → 42501
