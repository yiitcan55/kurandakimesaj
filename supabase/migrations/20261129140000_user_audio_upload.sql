-- KULLANICI SES DOSYASI YÜKLEME (2026-11-29).
--
-- Kullanıcı Video Edit'te cihazından ses dosyası (mp3 / m4a / aac) yükleyip
-- ses katmanı ('aud') olarak kullanabilir. Dosya kendi uzantısı ve türüyle
-- yazarın `post-media/<uid>/` klasörüne gider (iOS oynatıcısı uzantıya bakar).
--
--   * post-media kovası: izinli türlere audio/mpeg, audio/mp4, audio/aac eklenir
--     (boyut sınırı aynı: 20 MB). Önceki liste 20260725140000'den AYNEN korunur.
--   * katman doğrulayıcı: 'aud.u' artık .mp4 | .mp3 | .m4a | .aac kabul eder;
--     geri kalan 20261129120000 tanımının TAMAMI (değişiklik yalnız bu regex).
--
-- DOKUNULMAYANLAR: `feed_posts_moderation_guard`, RLS, kova politikaları,
-- `is_own_post_media` (keyfi ses URL'i hâlâ YOK). Telif onayı istemcide şart.

update storage.buckets
   set allowed_mime_types = array[
         'image/png',
         'image/jpeg',
         'image/webp',
         'video/mp4',
         'audio/mpeg',                       -- kullanıcı sesi (.mp3)
         'audio/mp4',                        -- kullanıcı sesi (.m4a)
         'audio/aac'                         -- kullanıcı sesi (.aac)
       ]
 where id = 'post-media';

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
  aud_count int := 0;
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
      when 'aud'  then common || array['u','d']
      when 'stk'  then common || array['k']
      when 'box'  then common || array['c','bw','bh','rad']
      else null end;
    if keys is null then return false; end if;
    -- İsteğe bağlı anahtarlar (yazılmayabilir).
    opt := case t
      when 'img' then array['fx']
      when 'vid' then array['fx','snd']
      when 'ayah' then array['a2']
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
      -- "Hepsi birlikte": a..a2 tek kutuda, en çok 10 ayet.
      if item ? 'a2' and (jsonb_typeof(item -> 'a2') <> 'number'
          or (item ->> 'a2')::numeric <> trunc((item ->> 'a2')::numeric)
          or (item ->> 'a2')::numeric < (item ->> 'a')::numeric
          or (item ->> 'a2')::numeric > 286
          or (item ->> 'a2')::numeric - (item ->> 'a')::numeric >= 10) then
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
      if item ? 'snd' and jsonb_typeof(item -> 'snd') <> 'boolean' then
        return false;
      end if;
    elsif t = 'aud' then
      -- Ses: videodan ayrılan (.mp4) ya da kullanıcının yüklediği (.mp3/.m4a/
      -- .aac) dosya; yalnız yazarın kendi post-media klasöründen.
      aud_count := aud_count + 1;
      if aud_count > 4
         or jsonb_typeof(item -> 'u') <> 'string'
         or (item ->> 'u') = ''
         or not coalesce(public.is_own_post_media(item ->> 'u', owner), false)
         or (item ->> 'u') !~ '\.(mp4|mp3|m4a|aac)$'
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
