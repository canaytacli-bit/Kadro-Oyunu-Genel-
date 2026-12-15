-- Kadro Düellosu: kullanıcılar, sıra tabanlı (davetli) maçlar, token ve market
-- Supabase > SQL Editor'e yapıştırıp "Run" demen yeterli. Birden fazla çalıştırmak zarar vermez.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.kd_users (
  id uuid primary key default gen_random_uuid(),
  username text not null,
  pass_hash text not null,
  email text,
  color text not null default '#e53935',
  kit text not null default 'duz',
  created_at timestamptz not null default now()
);
create unique index if not exists kd_users_name on public.kd_users (lower(username));

create table if not exists public.kd_sessions (
  token text primary key,
  user_id uuid not null references public.kd_users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.kd_matches (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  inviter uuid not null references public.kd_users(id) on delete cascade,
  invitee uuid not null references public.kd_users(id) on delete cascade,
  kisit text not null,
  time_limit int not null default 0,          -- saniye, 0 = süresiz
  inviter_team jsonb not null,
  invitee_team jsonb,
  invitee_opened_at timestamptz,
  invitee_done_at timestamptz,
  status text not null default 'pending',     -- pending | judging | done | declined
  result jsonb,
  done_at timestamptz,
  league_id uuid                               -- ileride lig maçları için
);
create index if not exists kd_matches_inviter on public.kd_matches (inviter, created_at desc);
create index if not exists kd_matches_invitee on public.kd_matches (invitee, created_at desc);
-- tek kişilik (rastgele rakip) maçlar: rakip bulunana kadar invitee boş kalır
alter table public.kd_matches alter column invitee drop not null;
alter table public.kd_matches add column if not exists is_random boolean not null default false;
create index if not exists kd_matches_open_random on public.kd_matches (created_at) where is_random and invitee is null;

-- tablolara doğrudan erişim kapalı; her şey aşağıdaki fonksiyonlarla yapılır
alter table public.kd_users enable row level security;
alter table public.kd_sessions enable row level security;
alter table public.kd_matches enable row level security;
revoke all on public.kd_users, public.kd_sessions, public.kd_matches from anon, authenticated;

create or replace function public.kd_uid(p_token text) returns uuid
language sql stable security definer set search_path = public, extensions as $$
  select user_id from kd_sessions where token = p_token
$$;

create or replace function public.kd_profile(u kd_users) returns json
language sql stable as $$
  select json_build_object('id', u.id, 'username', u.username, 'color', u.color, 'kit', u.kit, 'email', u.email)
$$;

create or replace function public.kd_new_session(p_uid uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare t text := encode(gen_random_bytes(24), 'hex');
begin
  insert into kd_sessions(token, user_id) values (t, p_uid);
  return t;
end $$;

create or replace function public.kd_register(p_username text, p_password text, p_email text default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users; n text := btrim(coalesce(p_username, ''));
begin
  if n !~ '^[A-Za-z0-9_.çğıöşüÇĞİÖŞÜ]{3,20}$' then raise exception 'Kullanıcı adı 3-20 harf/rakam olmalı (boşluk yok).'; end if;
  if length(coalesce(p_password, '')) < 4 then raise exception 'Şifre en az 4 karakter olmalı.'; end if;
  if exists (select 1 from kd_users where lower(username) = lower(n)) then raise exception 'Bu kullanıcı adı alınmış.'; end if;
  insert into kd_users(username, pass_hash, email) values (n, crypt(p_password, gen_salt('bf')), nullif(btrim(coalesce(p_email, '')), ''))
  returning * into u;
  return json_build_object('token', kd_new_session(u.id), 'user', kd_profile(u));
end $$;

create or replace function public.kd_login(p_username text, p_password text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users;
begin
  select * into u from kd_users where lower(username) = lower(btrim(coalesce(p_username, '')));
  if u.id is null or u.pass_hash <> crypt(coalesce(p_password, ''), u.pass_hash) then
    perform pg_sleep(0.5);
    raise exception 'Kullanıcı adı ya da şifre yanlış.';
  end if;
  return json_build_object('token', kd_new_session(u.id), 'user', kd_profile(u));
end $$;

create or replace function public.kd_logout(p_token text) returns void
language sql security definer set search_path = public, extensions as $$
  delete from kd_sessions where token = p_token
$$;

create or replace function public.kd_me(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users;
begin
  select * into u from kd_users where id = kd_uid(p_token);
  if u.id is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return kd_profile(u);
end $$;

create or replace function public.kd_update_profile(p_token text, p_color text, p_kit text, p_email text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users; me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  update kd_users set
    color = case when p_color ~ '^#[0-9a-fA-F]{6}$' then p_color else color end,
    kit = case when p_kit ~ '^[a-z_]{2,16}$' then p_kit else kit end,
    email = case when p_email is null then email else nullif(btrim(p_email), '') end
  where id = me returning * into u;
  return kd_profile(u);
end $$;

create or replace function public.kd_change_password(p_token text, p_old text, p_new text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); h text;
begin
  select pass_hash into h from kd_users where id = me;
  if me is null or h <> crypt(coalesce(p_old, ''), h) then raise exception 'Mevcut şifre yanlış.'; end if;
  if length(coalesce(p_new, '')) < 4 then raise exception 'Şifre en az 4 karakter olmalı.'; end if;
  update kd_users set pass_hash = crypt(p_new, gen_salt('bf')) where id = me;
end $$;

create or replace function public.kd_find_users(p_token text, p_q text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return coalesce((select json_agg(x) from (
    select username, color, kit from kd_users
    where id <> me and lower(username) like lower(btrim(coalesce(p_q, ''))) || '%' and length(btrim(coalesce(p_q, ''))) >= 1
    order by length(username), username limit 8) x), '[]'::json);
end $$;

-- son rakipler (davet ekranında hızlı seçim için)
create or replace function public.kd_recent_opponents(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return coalesce((select json_agg(x) from (
    select u.username, u.color, u.kit, max(m.created_at) last from kd_matches m
    join kd_users u on u.id = case when m.inviter = me then m.invitee else m.inviter end
    where m.inviter = me or m.invitee = me
    group by u.username, u.color, u.kit order by last desc limit 8) x), '[]'::json);
end $$;

-- =====================================================================
-- TOKEN SİSTEMİ VE MARKET
-- Davet atmak 2 token. Her gün (Türkiye saatiyle gece 00:00'da) 3 hediye token verilir,
-- kullanılmayan hediye tokenler ertesi güne geçmez. Video ve market tokenleri kalıcıdır.
-- Harcarken önce hediye tokenler kullanılır.
-- =====================================================================
alter table public.kd_users add column if not exists tok_gift int not null default 0;
alter table public.kd_users add column if not exists tok_gift_day date not null default date '2000-01-01';
alter table public.kd_users add column if not exists tok_bank int not null default 0;
alter table public.kd_users add column if not exists ad_day date not null default date '2000-01-01';
alter table public.kd_users add column if not exists ad_count int not null default 0;
alter table public.kd_users add column if not exists ad_started_at timestamptz;

-- her token hareketi kaydedilir (kim, ne kadar, neden)
create table if not exists public.kd_token_log (
  id bigserial primary key,
  created_at timestamptz not null default now(),
  user_id uuid not null references public.kd_users(id) on delete cascade,
  delta int not null,
  kind text not null,          -- hediye | video | satin_alma_deneme | davet
  note text
);
create index if not exists kd_token_log_user on public.kd_token_log (user_id, created_at desc);
alter table public.kd_token_log enable row level security;
revoke all on public.kd_token_log from anon, authenticated;

create or replace function public.kd_today() returns date
language sql stable as $$ select (now() at time zone 'Europe/Istanbul')::date $$;

-- günün hediye tokenleri: yeni günse eskiler silinir, 3 yenisi verilir
create or replace function public.kd_refresh_tokens(p_uid uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  update kd_users set tok_gift = 100, tok_gift_day = kd_today() where id = p_uid and tok_gift_day < kd_today();
  if found then insert into kd_token_log(user_id, delta, kind) values (p_uid, 100, 'hediye'); end if;
end $$;

create or replace function public.kd_wallet_of(p_uid uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users;
begin
  perform kd_refresh_tokens(p_uid);
  select * into u from kd_users where id = p_uid;
  return json_build_object('gift', u.tok_gift, 'bank', u.tok_bank, 'total', u.tok_gift + u.tok_bank,
    'ads_left', greatest(0, 20 - case when u.ad_day = kd_today() then u.ad_count else 0 end),
    'invite_cost', 2, 'random_cost', 1, 'ad_reward', 2);
end $$;

-- token harca (önce hediye, sonra kalıcı); yetmezse hata
create or replace function public.kd_spend(p_uid uuid, p_n int, p_kind text, p_note text default null) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users; g int;
begin
  perform kd_refresh_tokens(p_uid);
  select * into u from kd_users where id = p_uid for update;
  if u.tok_gift + u.tok_bank < p_n then
    raise exception 'Yeterli tokenin yok (% gerekiyor, sende % var). Video izleyerek ya da marketten token alabilirsin.', p_n, u.tok_gift + u.tok_bank;
  end if;
  g := least(u.tok_gift, p_n);
  update kd_users set tok_gift = tok_gift - g, tok_bank = tok_bank - (p_n - g) where id = p_uid;
  insert into kd_token_log(user_id, delta, kind, note) values (p_uid, -p_n, p_kind, p_note);
end $$;

create or replace function public.kd_wallet(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return kd_wallet_of(me);
end $$;

-- video başladı (ödül ancak video bitince, en az 14 saniye sonra alınabilir)
create or replace function public.kd_ad_start(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); u kd_users;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into u from kd_users where id = me;
  if u.ad_day = kd_today() and u.ad_count >= 20 then raise exception 'Bugünlük video hakkın bitti. Yarın yine izleyebilirsin.'; end if;
  update kd_users set ad_started_at = now() where id = me;
  return kd_wallet_of(me);
end $$;

-- video bitti: +2 kalıcı token
create or replace function public.kd_ad_reward(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); u kd_users;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into u from kd_users where id = me for update;
  if u.ad_started_at is null or now() - u.ad_started_at < interval '14 seconds' then raise exception 'Video tamamlanmadı.'; end if;
  if u.ad_day <> kd_today() then u.ad_count := 0; end if;
  if u.ad_count >= 20 then raise exception 'Bugünlük video hakkın bitti. Yarın yine izleyebilirsin.'; end if;
  update kd_users set ad_started_at = null, ad_day = kd_today(), ad_count = u.ad_count + 1, tok_bank = tok_bank + 2 where id = me;
  insert into kd_token_log(user_id, delta, kind) values (me, 2, 'video');
  return kd_wallet_of(me);
end $$;

-- market: token paketi (1 token = 1 TL). ŞİMDİLİK DENEME: gerçek ödeme yok, Google Play ödemesi eklenince değişecek.
create or replace function public.kd_buy_tokens(p_token text, p_amount int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_amount not in (5, 10, 25, 50, 100) then raise exception 'Böyle bir paket yok.'; end if;
  update kd_users set tok_bank = tok_bank + p_amount where id = me;
  insert into kd_token_log(user_id, delta, kind, note) values (me, p_amount, 'satin_alma_deneme', p_amount || ' TL (deneme, para çekilmedi)');
  return kd_wallet_of(me);
end $$;

create or replace function public.kd_create_invite(p_token text, p_opponent text, p_time int, p_kisit text, p_team jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); opp uuid; mid uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into opp from kd_users where lower(username) = lower(btrim(coalesce(p_opponent, '')));
  if opp is null then raise exception 'Böyle bir kullanıcı yok.'; end if;
  if opp = me then raise exception 'Kendine davet atamazsın.'; end if;
  if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
  if length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  perform kd_spend(me, 2, 'davet', p_opponent);  -- davet atmak 2 token
  insert into kd_matches(inviter, invitee, kisit, time_limit, inviter_team)
  values (me, opp, p_kisit, greatest(0, least(coalesce(p_time, 0), 3600)), p_team) returning id into mid;
  return json_build_object('id', mid, 'wallet', kd_wallet_of(me));
end $$;

-- bir maçın, soran kişiye görünen hali (rakibin kadrosu ve kısıt sadece zamanı gelince)
create or replace function public.kd_match_view(m kd_matches, me uuid) returns json
language sql stable security definer set search_path = public, extensions as $$
  select json_build_object(
    'id', m.id, 'created_at', m.created_at, 'status', m.status, 'time_limit', m.time_limit,
    'role', case when m.inviter = me then 'inviter' else 'invitee' end, 'random', m.is_random,
    'opponent', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit) from kd_users u
                 where u.id = case when m.inviter = me then m.invitee else m.inviter end),
    'me', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit) from kd_users u where u.id = me),
    'kisit', case when m.inviter = me or m.invitee_opened_at is not null then m.kisit end,
    'opened_at', m.invitee_opened_at, 'now', now(),
    'my_team', case when m.inviter = me then m.inviter_team else m.invitee_team end,
    'opp_team', case when m.status in ('judging', 'done') then case when m.inviter = me then m.invitee_team else m.inviter_team end end,
    'inviter_team', case when m.status in ('judging', 'done') then m.inviter_team end,
    'invitee_team', case when m.status in ('judging', 'done') then m.invitee_team end,
    'result', m.result, 'done_at', m.done_at)
$$;

create or replace function public.kd_my_matches(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  -- liste için hafif görünüm: kadrolar ve hakem raporu yok, sadece skor
  return coalesce((select json_agg(v) from (
    select (kd_match_view(m, me)::jsonb - 'result' - 'inviter_team' - 'invitee_team' - 'opp_team' - 'my_team')
           || jsonb_build_object('score', m.result -> 'score', 'winner', m.result -> 'winner') as v
    from kd_matches m where (m.inviter = me or m.invitee = me) and m.status <> 'declined'
    order by m.created_at desc limit 60) x), '[]'::json);
end $$;

create or replace function public.kd_get_match(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me);
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  return kd_match_view(m, me);
end $$;

-- davet edilen daveti açar: kısıt görünür ve süresi o an başlar
create or replace function public.kd_open_invite(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  update kd_matches set invitee_opened_at = coalesce(invitee_opened_at, now())
  where id = p_id and invitee = me and status = 'pending' returning * into m;
  if m.id is null then select * into m from kd_matches where id = p_id and (inviter = me or invitee = me); end if;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  return kd_match_view(m, me);
end $$;

create or replace function public.kd_decline(p_token text, p_id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  update kd_matches set status = 'declined' where id = p_id and invitee = me and status = 'pending' and invitee_opened_at is null;
end $$;

-- davet edilen kadrosunu teslim eder; iki kadro birden döner (hakem için)
create or replace function public.kd_submit_team(p_token text, p_id uuid, p_team jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  update kd_matches set invitee_team = p_team, invitee_done_at = now(), status = 'judging'
  where id = p_id and invitee = me and status = 'pending' and invitee_opened_at is not null returning * into m;
  if m.id is null then select * into m from kd_matches where id = p_id and (inviter = me or invitee = me); end if;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  return kd_match_view(m, me);
end $$;

-- hakem sonucu kaydedilir (ilk kaydeden geçerli; sonuç sonradan değişmez)
create or replace function public.kd_save_result(p_token text, p_id uuid, p_result jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(p_result::text) > 60000 then raise exception 'Sonuç çok uzun.'; end if;
  update kd_matches set result = p_result, status = 'done', done_at = now()
  where id = p_id and (inviter = me or invitee = me) and status = 'judging' and result is null returning * into m;
  if m.id is null then select * into m from kd_matches where id = p_id and (inviter = me or invitee = me); end if;
  return kd_match_view(m, me);
end $$;

-- =====================================================================
-- TEK KİŞİLİK: rastgele, tanımadığın biriyle maç (1 token)
-- "Oyun bul": bekleyen bir rastgele maç varsa ona katılırsın (soru açılır, süren başlar);
-- yoksa sen kadronu kurarsın ve maçın, sonra "Oyun bul" diyen ilk kişiye gider.
-- =====================================================================
create or replace function public.kd_random_join(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into m from kd_matches
  where is_random and invitee is null and status = 'pending' and inviter <> me
  order by created_at limit 1 for update skip locked;
  if m.id is null then return json_build_object('joined', false, 'wallet', kd_wallet_of(me)); end if;
  perform kd_spend(me, 1, 'tek_kisilik', m.id::text);
  update kd_matches set invitee = me, invitee_opened_at = now() where id = m.id returning * into m;
  return json_build_object('joined', true, 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
end $$;

create or replace function public.kd_random_create(p_token text, p_time int, p_kisit text, p_team jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); mid uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
  if length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  if (select count(*) from kd_matches where inviter = me and is_random and invitee is null and status = 'pending') >= 3 then
    raise exception 'Zaten rakip bekleyen 3 maçın var. Biri eşleşince yenisini açabilirsin.';
  end if;
  perform kd_spend(me, 1, 'tek_kisilik', null);
  insert into kd_matches(inviter, invitee, kisit, time_limit, inviter_team, is_random)
  values (me, null, p_kisit, greatest(0, least(coalesce(p_time, 0), 3600)), p_team, true) returning id into mid;
  return json_build_object('id', mid, 'wallet', kd_wallet_of(me));
end $$;

-- =====================================================================
-- TEK KİŞİLİK PUANI VE LİG: süre seçimi (5 dk / 20 dk / 1 saat / Fark Etmez),
-- Elo puanı (herkes 1000 ile başlar), puanı yakın rakiplerle eşleşme,
-- aynı iki oyuncu aynı gün en fazla 2 kez eşleşir, lig listesi.
-- =====================================================================
alter table public.kd_users add column if not exists rating int not null default 1000;
alter table public.kd_users add column if not exists r_played int not null default 0;
alter table public.kd_users add column if not exists r_won int not null default 0;
alter table public.kd_users add column if not exists r_lost int not null default 0;
alter table public.kd_matches add column if not exists elo jsonb;
create index if not exists kd_users_rating on public.kd_users (rating desc) where r_played > 0;

-- maç bitince puanları günceller (sadece tek kişilik, sadece bir kez)
create or replace function public.kd_rate_match(p_id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare m kd_matches; ra int; rb int; ea float; sa float; d int; w int;
begin
  select * into m from kd_matches where id = p_id for update;
  if m.id is null or not m.is_random or m.invitee is null or m.status <> 'done' or m.elo is not null then return; end if;
  w := case when (m.result ->> 'winner') = '1' then 1 when (m.result ->> 'winner') = '0' then 0 else null end;
  if w is null then return; end if;
  select rating into ra from kd_users where id = m.inviter for update;
  select rating into rb from kd_users where id = m.invitee for update;
  ea := 1.0 / (1.0 + power(10.0, (rb - ra) / 400.0));
  sa := case when w = 0 then 1.0 else 0.0 end;
  d := round(32 * (sa - ea));
  if d = 0 then d := case when w = 0 then 1 else -1 end; end if;
  update kd_users set rating = greatest(100, rating + d), r_played = r_played + 1,
    r_won = r_won + case when w = 0 then 1 else 0 end, r_lost = r_lost + case when w = 1 then 1 else 0 end where id = m.inviter;
  update kd_users set rating = greatest(100, rating - d), r_played = r_played + 1,
    r_won = r_won + case when w = 1 then 1 else 0 end, r_lost = r_lost + case when w = 0 then 1 else 0 end where id = m.invitee;
  update kd_matches set elo = jsonb_build_object('inviter', d, 'invitee', -d,
    'inviter_after', (select rating from kd_users where id = m.inviter), 'invitee_after', (select rating from kd_users where id = m.invitee))
  where id = m.id;
end $$;

-- sonuç kaydı: tek kişilik maçta puanları da işler
create or replace function public.kd_save_result(p_token text, p_id uuid, p_result jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(p_result::text) > 60000 then raise exception 'Sonuç çok uzun.'; end if;
  update kd_matches set result = p_result, status = 'done', done_at = now()
  where id = p_id and (inviter = me or invitee = me) and status = 'judging' and result is null returning * into m;
  if m.id is not null and m.is_random then perform kd_rate_match(m.id); end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me);
  return kd_match_view(m, me);
end $$;

-- maç görünümüne puan değişimi eklenir
create or replace function public.kd_match_view(m kd_matches, me uuid) returns json
language sql stable security definer set search_path = public, extensions as $$
  select json_build_object(
    'id', m.id, 'created_at', m.created_at, 'status', m.status, 'time_limit', m.time_limit,
    'role', case when m.inviter = me then 'inviter' else 'invitee' end, 'random', m.is_random,
    'opponent', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'rating', u.rating) from kd_users u
                 where u.id = case when m.inviter = me then m.invitee else m.inviter end),
    'me', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'rating', u.rating) from kd_users u where u.id = me),
    'kisit', case when m.inviter = me or m.invitee_opened_at is not null then m.kisit end,
    'opened_at', m.invitee_opened_at, 'now', now(),
    'my_team', case when m.inviter = me then m.inviter_team else m.invitee_team end,
    'opp_team', case when m.status in ('judging', 'done') then case when m.inviter = me then m.invitee_team else m.inviter_team end end,
    'inviter_team', case when m.status in ('judging', 'done') then m.inviter_team end,
    'invitee_team', case when m.status in ('judging', 'done') then m.invitee_team end,
    'result', m.result, 'done_at', m.done_at,
    'elo', case when m.elo is not null then case when m.inviter = me then m.elo -> 'inviter' else m.elo -> 'invitee' end end)
$$;

-- "Oyun bul": p_time = 300 / 1200 / 3600, 0 = fark etmez.
-- Puanı en yakın rakibi seçer; beklerken aralık genişler (200 puan + bekleyen her dakika için 25).
-- Aynı iki kişi aynı gün (Türkiye saati) en fazla 2 kez eşleşir.
drop function if exists public.kd_random_join(text);
create or replace function public.kd_random_join(p_token text, p_time int default 0) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches; myr int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select rating into myr from kd_users where id = me;
  select k.* into m from kd_matches k join kd_users u on u.id = k.inviter
  where k.is_random and k.invitee is null and k.status = 'pending' and k.inviter <> me
    and (coalesce(p_time, 0) = 0 or k.time_limit = p_time)
    and abs(u.rating - myr) <= 200 + 25 * extract(epoch from now() - k.created_at) / 60
    and (select count(*) from kd_matches x where x.is_random and x.invitee_opened_at is not null
         and ((x.inviter = me and x.invitee = k.inviter) or (x.inviter = k.inviter and x.invitee = me))
         and (x.invitee_opened_at at time zone 'Europe/Istanbul')::date = kd_today()) < 2
  order by abs(u.rating - myr), k.created_at limit 1 for update of k skip locked;
  if m.id is null then return json_build_object('joined', false, 'wallet', kd_wallet_of(me)); end if;
  perform kd_spend(me, 1, 'tek_kisilik', m.id::text);
  update kd_matches set invitee = me, invitee_opened_at = now() where id = m.id returning * into m;
  return json_build_object('joined', true, 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
end $$;

-- lig listesi: en az bir tek kişilik maç oynamış herkes, puana göre
create or replace function public.kd_leaderboard(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  return json_build_object(
    'top', coalesce((select json_agg(x) from (
      select rank() over (order by rating desc) as rank, username, color, kit, rating, r_played as played, r_won as won, r_lost as lost, (id = me) as me
      from kd_users where r_played > 0 order by rating desc, r_won desc, lower(username) limit 100) x), '[]'::json),
    'me', (select json_build_object('rating', u.rating, 'played', u.r_played, 'won', u.r_won, 'lost', u.r_lost,
             'rank', case when u.r_played > 0 then (select count(*) + 1 from kd_users v where v.r_played > 0 and v.rating > u.rating) end,
             'total', (select count(*) from kd_users v where v.r_played > 0))
           from kd_users u where u.id = me));
end $$;
revoke all on function public.kd_rate_match(uuid) from public, anon, authenticated;
grant execute on function public.kd_random_join(text, int), public.kd_leaderboard(text) to anon, authenticated;

-- ŞİMDİLİK (test dönemi): günlük hediye 100 token. Bugün eski kuralla 3 alanlara bugünün 100'ü hemen verilir (bir kez).
update kd_users u set tok_gift_day = date '2000-01-01'
where u.tok_gift_day = kd_today()
  and exists (select 1 from kd_token_log l where l.user_id = u.id and l.kind = 'hediye' and l.delta = 3 and (l.created_at at time zone 'Europe/Istanbul')::date = kd_today())
  and not exists (select 1 from kd_token_log l where l.user_id = u.id and l.kind = 'hediye' and l.delta = 100 and (l.created_at at time zone 'Europe/Istanbul')::date = kd_today());

-- yalnızca fonksiyonlar herkese açık
revoke all on function public.kd_uid(text), public.kd_new_session(uuid), public.kd_profile(kd_users), public.kd_match_view(kd_matches, uuid) from public, anon, authenticated;
revoke all on function public.kd_refresh_tokens(uuid), public.kd_wallet_of(uuid), public.kd_spend(uuid, int, text, text) from public, anon, authenticated;
grant execute on function public.kd_register(text, text, text), public.kd_login(text, text), public.kd_logout(text), public.kd_me(text),
  public.kd_update_profile(text, text, text, text), public.kd_change_password(text, text, text), public.kd_find_users(text, text),
  public.kd_recent_opponents(text), public.kd_create_invite(text, text, int, text, jsonb), public.kd_my_matches(text),
  public.kd_get_match(text, uuid), public.kd_open_invite(text, uuid), public.kd_decline(text, uuid),
  public.kd_submit_team(text, uuid, jsonb), public.kd_save_result(text, uuid, jsonb),
  public.kd_random_join(text, int), public.kd_random_create(text, int, text, jsonb),
  public.kd_wallet(text), public.kd_ad_start(text), public.kd_ad_reward(text), public.kd_buy_tokens(text, int), public.kd_leaderboard(text) to anon, authenticated;
notify pgrst, 'reload schema';
