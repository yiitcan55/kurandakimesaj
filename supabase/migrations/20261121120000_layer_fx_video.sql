-- VIDEO EDIT — NESNE EFEKTLERİ + VIDEO KATMANI (2026-11-21).
--
-- "Gelişmiş düzenle" kaldırıldı; araçları (Kırp/Döndür · Ayar · Filtre ·
-- Bulanıklık) artık nesne başına:
--   * img / vid katmanı : isteğe bağlı `fx` nesnesi
--   * box katmanı       : isteğe bağlı `bl` (buzlu cam bulanıklığı)
--   * video arka plan   : yeni `feed_posts.bg_fx` kolonu
-- Yeni katman türü `vid`: yazarın kendi post-media .mp4'ü, SESSİZ oynar.
-- `meal_cue_style` 'arabic_only' değerini kabul eder (videodan ayet bul →
-- yalnız Arapça altyazı).
--
-- Dart aynası: lib/domain/studio_layers.dart (`LayerFx.fromJson`,
-- `StudioLayer.fromJson`). Kurallar birlikte değişmeli.
--
-- fx nesnesi (yalnız varsayılandan farklı anahtarlar yazılır):
--   c  : [l,t,r,b] her biri 0..0.45     q  : 0..3 tamsayı (90° dönüş)
--   fh : boolean (aynala)               b,k,s : -1..1 (parlaklık/kontrast/doygunluk)
--   f  : none|mono|sepia|warm|cool|vivid|fade        bl : 0..20
--
-- DOKUNULMAYANLAR: `feed_posts_moderation_guard`, RLS. `bg_fx` "bir kez
-- yazılır" kilidine eklenir.

-- ════════════════════════════════════════════════════════════════════════════
-- 1. fx DOĞRULAMA
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.is_valid_layer_fx(fx jsonb)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  k text;
  v jsonb;
begin
  if fx is null or jsonb_typeof(fx) <> 'object' then return false; end if;
  for k, v in select * from jsonb_each(fx) loop
    if k = 'c' then
      if jsonb_typeof(v) <> 'array' or jsonb_array_length(v) <> 4 then
        return false;
      end if;
      if exists (select 1 from jsonb_array_elements(v) e
                 where jsonb_typeof(e) <> 'number'
                    or (e #>> '{}')::numeric not between 0 and 0.45) then
        return false;
      end if;
    elsif k = 'q' then
      if jsonb_typeof(v) <> 'number'
         or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric)
         or (v #>> '{}')::numeric not between 0 and 3 then
        return false;
      end if;
    elsif k = 'fh' then
      if jsonb_typeof(v) <> 'boolean' then return false; end if;
    elsif k in ('b', 'k', 's') then
      if jsonb_typeof(v) <> 'number'
         or (v #>> '{}')::numeric not between -1 and 1 then
        return false;
      end if;
    elsif k = 'f' then
      if jsonb_typeof(v) <> 'string' or (v #>> '{}') not in
         ('none','mono','sepia','warm','cool','vivid','fade') then
        return false;
      end if;
    elsif k = 'bl' then
      if jsonb_typeof(v) <> 'number'
         or (v #>> '{}')::numeric not between 0 and 20 then
        return false;
      end if;
    else
      return false;
    end if;
  end loop;
  return true;
exception when others then
  return false;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. KATMAN DOĞRULAMA — 20261120140000 tanımının TAMAMI + vid / fx / box bl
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
  opt text[];
  ids text[] := '{}';
  img_count int := 0;
  common text[] := array['t','id','s','e','x','y','sc','r','o'];
begin
  if l is null or jsonb_typeof(l) <> 'array' then return false; end if;
  if jsonb_array_length(l) not between 1 and 30 then return false; end if;
  if dur is null or owner is null then return false; end if;

  for item in select * from jsonb_array_elements(l) loop
    if jsonb_typeof(item) <> 'object' then return false; end if;
    t := item ->> 't';
    keys := case t
      when 'txt'  then common || array['tx','f','c','sz','w']
      when 'ayah' then common || array['su','a','m','f','c','sz','w']
      when 'img'  then common || array['u','ar']
      when 'vid'  then common || array['u','ar','d']
      when 'stk'  then common || array['k']
      when 'box'  then common || array['c','bw','bh','rad']
      else null end;
    if keys is null then return false; end if;
    -- İsteğe bağlı anahtarlar (yazılmayabilir).
    opt := case t
      when 'img' then array['fx']
      when 'vid' then array['fx']
      when 'box' then array['bl']
      else '{}'::text[] end;
    -- Zorunlular TAM; fazlası yalnız isteğe bağlılardan olabilir.
    if not (item ?& keys)
       or exists (select 1 from jsonb_object_keys(item) ok
                  where not (ok = any(keys) or ok = any(opt))) then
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

    -- Efekt (img/vid).
    if t in ('img','vid') and item ? 'fx'
       and not public.is_valid_layer_fx(item -> 'fx') then
      return false;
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
         or not coalesce(public.is_own_post_media(item ->> 'u', owner), false)
         or (item ->> 'u') !~ '\.png$'
         or jsonb_typeof(item -> 'ar') <> 'number'
         or (item ->> 'ar')::numeric not between 0.2 and 5 then
        return false;
      end if;
    elsif t = 'vid' then
      -- Kullanıcı kararı (2026-11-21): video katmanına ayrı sınır yok; genel
      -- 30 öğe sınırı geçerli. Yalnız yazarın kendi post-media .mp4'ü.
      if jsonb_typeof(item -> 'u') <> 'string'
         or (item ->> 'u') = ''
         or not coalesce(public.is_own_post_media(item ->> 'u', owner), false)
         or (item ->> 'u') !~ '\.mp4$'
         or jsonb_typeof(item -> 'ar') <> 'number'
         or (item ->> 'ar')::numeric not between 0.2 and 5
         or jsonb_typeof(item -> 'd') <> 'number'
         or (item ->> 'd')::numeric not between 0.1 and 600 then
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
      if item ? 'bl' and (jsonb_typeof(item -> 'bl') <> 'number'
                          or (item ->> 'bl')::numeric not between 0 and 20) then
        return false;
      end if;
    end if;
  end loop;
  return true;
exception when others then
  return false;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- 3. ARKA PLAN EFEKTİ (yalnız video arka plan; görselde PNG'ye girer)
-- ════════════════════════════════════════════════════════════════════════════
alter table public.feed_posts add column if not exists bg_fx jsonb;

do $$
begin
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_bg_fx_check') then
    alter table public.feed_posts add constraint feed_posts_bg_fx_check
      check (bg_fx is null
             or (kind = 'video' and public.is_valid_layer_fx(bg_fx)));
  end if;
end $$;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. meal_cue_style: 'arabic_only'
-- ════════════════════════════════════════════════════════════════════════════
alter table public.feed_posts drop constraint if exists feed_posts_meal_cue_style_check;
alter table public.feed_posts add constraint feed_posts_meal_cue_style_check
  check (meal_cue_style is null
         or meal_cue_style in ('default', 'large', 'arabic', 'arabic_only'));

-- ════════════════════════════════════════════════════════════════════════════
-- 5. KİLİT — 20261120160000 tanımının TAMAMI + bg_fx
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
          or new.layers is distinct from old.layers
          or new.audio_start_sec is distinct from old.audio_start_sec
          or new.user_audio_url is distinct from old.user_audio_url
          or new.bg_fx is distinct from old.bg_fx) then
    raise exception 'Yayınlanan gönderinin sesi ve görünümü değiştirilemez.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

-- SONDALAR (kullanıcı oturumunda, yorum):
--   layers: [{"t":"vid",...,"u":"<başkasının klasörü>.mp4"}]          → 23514
--   layers: [{"t":"img",...,"fx":{"f":"neon"}}]                       → 23514
--   insert ... kind 'still', bg_fx '{"f":"mono"}'                     → 23514
--   update feed_posts set bg_fx = null where ...                      → 42501
