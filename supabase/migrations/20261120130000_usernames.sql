-- Kullanıcı adı (@kullaniciadi): görünen isimden (display_name) AYRI, benzersiz
-- tanımlayıcı — aynı isimli kullanıcılar karışmasın.
--
-- `profiles.username text unique` init'ten beri var ama hiç doldurulmadı.
-- Bu göç: biçim kuralı + mevcut herkese otomatik ad + yeni kayıtlarda otomatik
-- ad + NOT NULL. Kullanıcı adını sonradan değiştirebilir (kolon yetkisi
-- 20261120120000'de zaten verili); biçim/benzersizlik DB'de zorlanır.
--
-- Biçim: küçük harf a-z, rakam, `_` ve `.`; 3–20 karakter (Instagram benzeri).
-- Küçük harf zorunlu olduğundan `unique` fiilen büyük/küçük harf duyarsızdır.

-- Görünen isimden aday kök: Türkçe harfler ASCII'ye, geçersiz karakterler `_`.
create or replace function public.username_base(name text)
returns text
language sql
immutable
as $$
  select coalesce(
    nullif(
      left(
        trim(both '_.' from
          regexp_replace(
            translate(lower(coalesce(name, '')), 'çğıöşüâîû', 'cgiosuaiu'),
            '[^a-z0-9_.]+', '_', 'g'
          )
        ),
        14
      ),
      ''
    ),
    'kullanici'
  );
$$;

-- Benzersiz ad üret: kök (+ gerekirse `_<4 hane>`). Kısa kök ≥3'e tamamlanır.
create or replace function public.generate_username(name text)
returns text
language plpgsql
volatile
set search_path = public, pg_temp
as $$
declare
  base text := public.username_base(name);
  candidate text;
begin
  if length(base) < 3 then
    base := base || '_kdm';
  end if;
  candidate := base;
  while exists (select 1 from public.profiles where username = candidate) loop
    candidate := base || '_' || lpad((floor(random() * 10000))::int::text, 4, '0');
  end loop;
  return candidate;
end; $$;

-- Mevcut satırlar: boş ya da kurala uymayan her kullanıcı adı yeniden üretilir.
do $$
declare
  r record;
begin
  for r in
    select id, display_name from public.profiles
    where username is null or username !~ '^[a-z0-9_.]{3,20}$'
    order by created_at
  loop
    update public.profiles
      set username = public.generate_username(r.display_name)
      where id = r.id;
  end loop;
end $$;

alter table public.profiles
  drop constraint if exists profiles_username_format;
alter table public.profiles
  add constraint profiles_username_format
  check (username ~ '^[a-z0-9_.]{3,20}$');
alter table public.profiles alter column username set not null;

-- Yeni kayıt → profil + otomatik kullanıcı adı.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  name text := coalesce(
    new.raw_user_meta_data->>'display_name',
    split_part(new.email, '@', 1)
  );
begin
  insert into public.profiles (id, display_name, username)
  values (new.id, name, public.generate_username(name))
  on conflict (id) do nothing;
  return new;
end; $$;
