-- =====================================================================
-- GOOGLE İLE GİRİŞ + TELEFON BİLDİRİMİ (Supabase > SQL Editor'de bir kez çalıştır)
-- Birden fazla çalıştırmak zarar vermez. Önce guvenlik-kurulum.sql çalışmış olmalı (kd_judge_ok).
-- 1) kd_users.google_sub: hesabın bağlı olduğu Google hesabı.
-- 2) kd_google_login: sadece sunucu (/api/google) çağırabilir; Google kimliğini sunucu doğrular.
-- 3) kd_push_devices: uygulamanın telefon bildirim adresleri; kd_push_load: kime bildirim gideceğine karar verir.
-- =====================================================================
alter table public.kd_users add column if not exists google_sub text;
create unique index if not exists kd_users_google on public.kd_users (google_sub) where google_sub is not null;

create or replace function public.kd_google_login(p_secret text, p_sub text, p_email text, p_name text, p_username text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users; n text := btrim(coalesce(p_username, '')); s text; i int := 0;
begin
  if not kd_judge_ok(p_secret) then raise exception 'Yetkisiz.'; end if;
  if coalesce(p_sub, '') = '' then raise exception 'Google kimliği eksik.'; end if;
  select * into u from kd_users where google_sub = p_sub;
  if u.id is not null then
    if coalesce(u.email, '') = '' and coalesce(p_email, '') <> '' then update kd_users set email = p_email where id = u.id returning * into u; end if;
    return json_build_object('token', kd_new_session(u.id), 'user', kd_profile(u));
  end if;
  -- ilk giriş: kullanıcı adı seçilmemişse öneri döndür
  if n = '' then
    s := regexp_replace(translate(lower(coalesce(nullif(btrim(p_name), ''), split_part(coalesce(p_email, ''), '@', 1), 'oyuncu')), ' -', '__'), '[^a-z0-9_.çğıöşü]', '', 'g');
    s := substr(s, 1, 16);
    if length(s) < 3 then s := 'oyuncu'; end if;
    while exists (select 1 from kd_users where lower(username) = lower(s || case when i = 0 then '' else i::text end)) and i < 500 loop
      i := i + 1 + floor(random() * 9)::int;
    end loop;
    return json_build_object('need_username', true, 'suggest', s || case when i = 0 then '' else i::text end);
  end if;
  if n !~ '^[A-Za-z0-9_.çğıöşüÇĞİÖŞÜ]{3,20}$' then raise exception 'Kullanıcı adı 3-20 harf/rakam olmalı (boşluk yok).'; end if;
  if lower(n) like 'silinmis%' then raise exception 'Bu kullanıcı adı alınmış.'; end if;
  if exists (select 1 from kd_users where lower(username) = lower(n)) then raise exception 'Bu kullanıcı adı alınmış.'; end if;
  insert into kd_users(username, pass_hash, email, google_sub)
    values (n, crypt(encode(gen_random_bytes(24), 'hex'), gen_salt('bf')), nullif(btrim(coalesce(p_email, '')), ''), p_sub)
    returning * into u;
  return json_build_object('token', kd_new_session(u.id), 'user', kd_profile(u), 'new', true);
end $$;
revoke all on function public.kd_google_login(text, text, text, text, text) from public;
grant execute on function public.kd_google_login(text, text, text, text, text) to anon, authenticated;

-- hesap silinince Google bağlantısı ve bildirim adresleri de silinsin
create or replace function public.kd_user_forget() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.username like 'silinmis\_%' and old.username not like 'silinmis\_%' then
    new.google_sub := null;
    delete from kd_push_devices where user_id = new.id;
  end if;
  return new;
end $$;
revoke all on function public.kd_user_forget() from public, anon, authenticated;

-- ---- telefon bildirimleri
create table if not exists public.kd_push_devices (
  fcm text primary key,
  user_id uuid not null references public.kd_users(id) on delete cascade,
  platform text not null default 'android',
  updated_at timestamptz not null default now()
);
create index if not exists kd_push_devices_user on public.kd_push_devices (user_id);
alter table public.kd_push_devices enable row level security;
revoke all on public.kd_push_devices from anon, authenticated;

create table if not exists public.kd_push_log (
  match_id uuid not null,
  user_id uuid not null,
  kind text not null,
  sent_at timestamptz not null default now(),
  primary key (match_id, user_id, kind)
);
alter table public.kd_push_log enable row level security;
revoke all on public.kd_push_log from anon, authenticated;

drop trigger if exists kd_user_forget on public.kd_users;
create trigger kd_user_forget before update of username on public.kd_users for each row execute function public.kd_user_forget();

-- uygulama açılınca telefonun bildirim adresini kaydeder (çıkış yapınca p_on=false ile siler)
create or replace function public.kd_push_register(p_token text, p_fcm text, p_on boolean default true) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if coalesce(p_fcm, '') = '' or length(p_fcm) > 4096 then raise exception 'Geçersiz bildirim adresi.'; end if;
  if not p_on then delete from kd_push_devices where fcm = p_fcm; return json_build_object('ok', true); end if;
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  insert into kd_push_devices(fcm, user_id, updated_at) values (p_fcm, me, now())
    on conflict (fcm) do update set user_id = excluded.user_id, updated_at = now();
  -- kullanıcı başına en fazla 5 cihaz
  delete from kd_push_devices where user_id = me and fcm not in (select fcm from kd_push_devices where user_id = me order by updated_at desc limit 5);
  return json_build_object('ok', true);
end $$;
revoke all on function public.kd_push_register(text, text, boolean) from public;
grant execute on function public.kd_push_register(text, text, boolean) to anon, authenticated;

-- sunucu (/api/push) sorar: bu maçta rakibe hangi bildirim gitmeli? Aynı bildirim aynı kişiye bir kez gider.
create or replace function public.kd_push_load(p_secret text, p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid; m kd_matches; other uuid; my_done timestamptz; other_done timestamptz; k text; nm text; reg text; devs json; plain boolean;
begin
  if not kd_judge_ok(p_secret) then raise exception 'Yetkisiz.'; end if;
  me := kd_uid(p_token);
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into m from kd_matches where id = p_id;
  if m.id is null or (m.inviter <> me and m.invitee is distinct from me) then return json_build_object('kind', null); end if;
  other := case when m.inviter = me then m.invitee else m.inviter end;
  if other is null then return json_build_object('kind', null); end if;
  other_done := case when m.inviter = me then m.invitee_done_at else m.inviter_done_at end;
  my_done := case when m.inviter = me then m.inviter_done_at else m.invitee_done_at end;
  plain := m.league_id is null and not m.is_random;  -- arkadaş daveti
  if m.status in ('judging', 'done') then k := 'result';
  elsif m.status = 'pending' and other_done is null and m.inviter = me and plain then k := 'invite';
  elsif m.status = 'pending' and other_done is null and my_done is not null and m.league_id is not null then k := 'turn';
  else return json_build_object('kind', null); end if;
  if m.created_at < now() - interval '14 days' then return json_build_object('kind', null); end if;
  insert into kd_push_log(match_id, user_id, kind) values (m.id, other, k) on conflict do nothing;
  if not found then return json_build_object('kind', null); end if;
  select username into nm from kd_users where id = me;
  select coalesce(region, 'tr') into reg from kd_users where id = other;
  select coalesce(json_agg(fcm), '[]'::json) into devs from kd_push_devices where user_id = other;
  return json_build_object('kind', k, 'from', nm, 'lang', case when reg = 'uk' then 'en' else 'tr' end, 'devices', devs);
end $$;
revoke all on function public.kd_push_load(text, text, uuid) from public;
grant execute on function public.kd_push_load(text, text, uuid) to anon, authenticated;

create or replace function public.kd_push_drop(p_secret text, p_fcm text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not kd_judge_ok(p_secret) then raise exception 'Yetkisiz.'; end if;
  delete from kd_push_devices where fcm = p_fcm;
end $$;
revoke all on function public.kd_push_drop(text, text) from public;
grant execute on function public.kd_push_drop(text, text) to anon, authenticated;

notify pgrst, 'reload schema';
select 'Google girişi ve bildirim kurulumu tamam' as durum;
