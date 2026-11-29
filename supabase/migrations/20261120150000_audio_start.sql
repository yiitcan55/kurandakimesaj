-- VIDEO EDIT SES KESME (2026-11-20) — `feed_posts.audio_start_sec`.
--
-- Küratörlü müzik (`audio_track_id`) parçanın bu saniyesinden başlar ve
-- `duration_sec` boyunca çalar (istemci: just_audio ClippingAudioSource).
-- Ses dosyası kesilmez/yüklenmez: yalnız bir sayı saklanır (K1).
-- Video kesme cihazda yapılır, yüklenen mp4 zaten kesilmiştir — kolon gerekmez.
--
-- DOKUNULMAYANLAR: `feed_posts_moderation_guard`, RLS. Kolon "bir kez
-- yazılır" kilidine eklenir: onaylanan gönderinin sesi sonradan değişmez.

alter table public.feed_posts add column if not exists audio_start_sec numeric;

do $$
begin
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.feed_posts'::regclass
                   and conname = 'feed_posts_audio_start_check') then
    alter table public.feed_posts add constraint feed_posts_audio_start_check
      check (audio_start_sec is null
             or (audio_track_id is not null
                 and audio_start_sec between 0 and 3600));
  end if;
end $$;

-- Kilit: 20261120140000'deki tanımın TAMAMI + audio_start_sec.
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
          or new.audio_start_sec is distinct from old.audio_start_sec) then
    raise exception 'Yayınlanan gönderinin sesi ve görünümü değiştirilemez.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

-- SONDALAR (kullanıcı oturumunda, yorum):
--   insert ... (audio_track_id null, audio_start_sec 5)   → 23514
--   insert ... (audio_start_sec 4000)                     → 23514
--   update feed_posts set audio_start_sec = 1 where ...   → 42501
