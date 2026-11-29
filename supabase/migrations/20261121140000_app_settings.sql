-- Uygulama uzaktan ayarları (yayın gerektirmeden değiştirilebilir).
-- İlk kullanım: Reels sponsorlu sayfası — `reel_ads` = {enabled, interval}.
-- İstemci: lib/data/ads.dart `reelAdConfigProvider` (bozuk değer → varsayılan,
-- interval en az 2).
-- Herkes okur (oturumsuz akış da reklam gösterir); YAZMA politikası yok →
-- yalnız panel / service_role değiştirir.
create table if not exists public.app_settings (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.app_settings enable row level security;

drop policy if exists "Herkes okuyabilir" on public.app_settings;
create policy "Herkes okuyabilir" on public.app_settings
  for select using (true);

grant select on public.app_settings to anon, authenticated;

insert into public.app_settings (key, value)
values ('reel_ads', '{"enabled": true, "interval": 5}')
on conflict (key) do nothing;
