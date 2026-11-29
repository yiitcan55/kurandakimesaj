-- VIDEO EDIT SES AYIRMA (2026-11-20) — `feed_posts.user_audio_url`.
--
-- Kullanıcı arka plan videosunu silip SESİNİ tutabilir: ses cihazda videodan
-- ayrılır (yeniden kodlama yok), yazarın kendi `post-media/<uid>/` klasörüne
-- mp4 (yalnız AAC izi) olarak yüklenir ve 'still' reel'de arka plan sesi
-- olarak çalar. Moderatör bu sesi onay kartında dinler.
--
-- Keyfi ses URL'i YOK: `is_own_post_media` yalnız yazarın kendi klasörünü
-- kabul eder. Küratörlü müzik / tilavet ile birlikte kullanılamaz.
--
-- DOKUNULMAYANLAR: `feed_posts_moderation_guard`, RLS, bucket ayarları
-- (`video/mp4` zaten izinli). Kolon "bir kez yazılır" kilidine eklenir.

alter table public.feed_posts add column if not exists user_audio_url text;

do $$
begin
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_user_audio_check') then
    alter table public.feed_posts add constraint feed_posts_user_audio_check
      check (user_audio_url is null
             or (user_audio_url <> ''
                 and public.is_own_post_media(user_audio_url, author_id)
                 and kind = 'still'
                 and audio_track_id is null
                 and recitation is null
                 and audio_start_sec is null));
  end if;
end $$;

-- Kilit: 20261120150000'deki tanımın TAMAMI + user_audio_url.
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
          or new.user_audio_url is distinct from old.user_audio_url) then
    raise exception 'Yayınlanan gönderinin sesi ve görünümü değiştirilemez.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

-- SONDALAR (kullanıcı oturumunda, yorum):
--   insert ... (kind 'still', user_audio_url başka kullanıcının klasörü) → 23514
--   insert ... (kind 'video', user_audio_url kendi klasörü)              → 23514
--   insert ... (audio_track_id dolu, user_audio_url dolu)               → 23514
--   update feed_posts set user_audio_url = null where ...               → 42501
