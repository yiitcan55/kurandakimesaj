-- KÜRATÖRLÜ DOĞA SESLERİ (2026-11-29) — müzik kütüphanesinin ilk parçaları.
--
-- Kullanıcı kararı: telifsiz, dini açıdan tartışmasız doğa/ambiyans sesleri
-- (enstrüman ve insan sesi yok). Kaynak: Wikimedia Commons; her dosya
-- "Public domain" ya da CC0 (lisans sayfası source_url'de). Dosyalar
-- Commons'ın MP3 dönüşümü olarak 'reel-audio' kovasına (doga/) yüklendi
-- (supabase storage cp --remote; kovaya kullanıcı yazamaz).
--
-- Yeniden çalıştırılabilir: aynı url varsa eklenmez.

insert into public.feed_audio_tracks
  (title, artist, url, license, source_url, duration_seconds, sort_order)
select v.title, v.artist, v.url, v.license, v.source_url, v.dur, v.ord
from (values
  ('Esinti ve kuş sesleri', 'ezwa', 'https://uytqxgcbohdlwwxemgyy.supabase.co/storage/v1/object/public/reel-audio/doga/esinti-kus.mp3', 'Public domain',
   'https://commons.wikimedia.org/wiki/File:Gentle_breeze_and_birds_singing.ogg', 33, 10),
  ('Cama vuran yağmur', 'cori', 'https://uytqxgcbohdlwwxemgyy.supabase.co/storage/v1/object/public/reel-audio/doga/yagmur-cam.mp3', 'Public domain',
   'https://commons.wikimedia.org/wiki/File:Rain_against_the_window.ogg', 82, 20),
  ('Yağmur, gök gürültüsü ve kuşlar', 'ezwa', 'https://uytqxgcbohdlwwxemgyy.supabase.co/storage/v1/object/public/reel-audio/doga/yagmur-gok-kus.mp3', 'Public domain',
   'https://commons.wikimedia.org/wiki/File:Rain_thunder_and_birds.ogg', 134, 30),
  ('Orman ambiyansı', 'nille', 'https://uytqxgcbohdlwwxemgyy.supabase.co/storage/v1/object/public/reel-audio/doga/orman.mp3', 'Public domain',
   'https://commons.wikimedia.org/wiki/File:20090610_0_ambience.ogg', 123, 40),
  ('Akarsu', 'Jarrod Stanley', 'https://uytqxgcbohdlwwxemgyy.supabase.co/storage/v1/object/public/reel-audio/doga/akarsu.mp3', 'CC0',
   'https://commons.wikimedia.org/wiki/File:James_River_Rapids_1.ogg', 300, 50)
) as v(title, artist, url, license, source_url, dur, ord)
where not exists (select 1 from public.feed_audio_tracks t where t.url = v.url);
