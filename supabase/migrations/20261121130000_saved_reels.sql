-- Kaydedilen reelsler — profil "Kaydedilenler" sekmesi (cihazlar arası).
-- İstemci: SyncRepository.pushSavedReel / deleteSavedReel / fetchSavedReelIds.
-- Yalnız sahibi okur/yazar; gönderi silinince kayıt da düşer.
create table if not exists public.saved_reels (
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  post_id    uuid not null references public.feed_posts(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);

create index if not exists saved_reels_user_created_idx
  on public.saved_reels (user_id, created_at desc);

alter table public.saved_reels enable row level security;

drop policy if exists "Kendi kayıtlarını yönetir" on public.saved_reels;
create policy "Kendi kayıtlarını yönetir" on public.saved_reels
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
