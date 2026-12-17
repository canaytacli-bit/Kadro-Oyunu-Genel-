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
-- ---- PREMIUM (deneme ödeme): 1 yıl, her gün 50 hediye token (normal üyelerde 10)
-- Rakamlar tek yerde: kd_gift_normal / kd_gift_premium / kd_premium_days
alter table public.kd_users add column if not exists premium_until timestamptz;
create or replace function public.kd_gift_normal() returns int language sql immutable as $$ select 10 $$;
create or replace function public.kd_gift_premium() returns int language sql immutable as $$ select 50 $$;
create or replace function public.kd_premium_days() returns int language sql immutable as $$ select 365 $$;

create or replace function public.kd_refresh_tokens(p_uid uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare g int;
begin
  select case when premium_until > now() then kd_gift_premium() else kd_gift_normal() end into g from kd_users where id = p_uid;
  update kd_users set tok_gift = g, tok_gift_day = kd_today() where id = p_uid and tok_gift_day < kd_today();
  if found then insert into kd_token_log(user_id, delta, kind) values (p_uid, g, 'hediye'); end if;
end $$;

create or replace function public.kd_wallet_of(p_uid uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users;
begin
  perform kd_refresh_tokens(p_uid);
  select * into u from kd_users where id = p_uid;
  return json_build_object('gift', u.tok_gift, 'bank', u.tok_bank, 'total', u.tok_gift + u.tok_bank,
    'ads_left', greatest(0, 20 - case when u.ad_day = kd_today() then u.ad_count else 0 end),
    'invite_cost', 2, 'random_cost', 1, 'ad_reward', 2,
    'premium_until', case when u.premium_until > now() then u.premium_until else null end,
    'gift_daily', case when u.premium_until > now() then kd_gift_premium() else kd_gift_normal() end);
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
declare me uuid := kd_uid(p_token); b int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_amount not in (5, 10, 25, 50, 100, 125, 250, 500) then raise exception 'Böyle bir paket yok.'; end if;
  b := case p_amount when 25 then 2 when 50 then 5 when 100 then 20 when 125 then 20 when 250 then 50 when 500 then 100 else 0 end; -- büyük paketlere bonus token
  update kd_users set tok_bank = tok_bank + p_amount + b where id = me;
  insert into kd_token_log(user_id, delta, kind, note) values (me, p_amount + b, 'satin_alma_deneme', p_amount || ' + ' || b || ' bonus token (deneme, para çekilmedi)');
  return kd_wallet_of(me);
end $$;

-- joker: 1., 2., 3. joker için 1, 2, 3 ... token
create or replace function public.kd_joker(p_token text, p_cost int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_cost is null or p_cost < 1 or p_cost > 11 then raise exception 'Joker ücreti hatalı.'; end if;
  perform kd_spend(me, p_cost, 'joker', p_cost || '. joker');
  return kd_wallet_of(me);
end $$;

-- premium satın alma (DENEME: para çekilmez). p_plan: 'ay' (30 gün) ya da 'yil' (365 gün). Süre varsa üstüne eklenir;
-- bugünkü hediye hemen premium miktarına tamamlanır. Premium üyeler de video izleyip token kazanabilir (zorunlu reklam yok).
drop function if exists public.kd_buy_premium(text);
create or replace function public.kd_buy_premium(p_token text, p_plan text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); d int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  d := case p_plan when 'ay' then 30 when 'yil' then kd_premium_days() else null end;
  if d is null then raise exception 'Böyle bir paket yok.'; end if;
  perform kd_refresh_tokens(me);
  update kd_users set premium_until = greatest(coalesce(premium_until, now()), now()) + make_interval(days => d),
    tok_gift = greatest(tok_gift, kd_gift_premium()) where id = me;
  insert into kd_token_log(user_id, delta, kind, note) values (me, 0, 'premium_deneme', 'Premium ' || d || ' gün (deneme, para çekilmedi)');
  return kd_wallet_of(me);
end $$;

create or replace function public.kd_create_invite(p_token text, p_opponent text, p_time int, p_kisit text, p_team jsonb default null) returns json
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

create or replace function public.kd_random_create(p_token text, p_time int, p_kisit text, p_team jsonb default null) returns json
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

-- =====================================================================
-- ARKADAŞLAR: kullanıcı adıyla ekle, karşı taraf kabul edince arkadaş olursunuz
-- =====================================================================
create table if not exists public.kd_friends (
  user_id uuid not null references public.kd_users(id) on delete cascade,   -- isteği gönderen
  friend_id uuid not null references public.kd_users(id) on delete cascade, -- isteği alan
  status text not null default 'pending',                                   -- pending | ok
  created_at timestamptz not null default now(),
  primary key (user_id, friend_id)
);
create unique index if not exists kd_friends_pair on public.kd_friends (least(user_id, friend_id), greatest(user_id, friend_id));
alter table public.kd_friends enable row level security;
revoke all on public.kd_friends from anon, authenticated;

create or replace function public.kd_is_friend(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from kd_friends where status = 'ok' and ((user_id = a and friend_id = b) or (user_id = b and friend_id = a)))
$$;

create or replace function public.kd_friends(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return json_build_object(
    'friends', coalesce((select json_agg(x order by lower(x.username)) from (
       select u.username, u.color, u.kit, u.rating from kd_friends f join kd_users u on u.id = case when f.user_id = me then f.friend_id else f.user_id end
       where f.status = 'ok' and (f.user_id = me or f.friend_id = me)) x), '[]'::json),
    'incoming', coalesce((select json_agg(x) from (
       select u.username, u.color, u.kit from kd_friends f join kd_users u on u.id = f.user_id
       where f.status = 'pending' and f.friend_id = me order by f.created_at desc) x), '[]'::json),
    'outgoing', coalesce((select json_agg(x) from (
       select u.username, u.color, u.kit from kd_friends f join kd_users u on u.id = f.friend_id
       where f.status = 'pending' and f.user_id = me order by f.created_at desc) x), '[]'::json));
end $$;

create or replace function public.kd_friend_add(p_token text, p_username text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); them uuid; f kd_friends;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into them from kd_users where lower(username) = lower(btrim(coalesce(p_username, '')));
  if them is null then raise exception 'Bu kullanıcı adıyla bir üye yok.'; end if;
  if them = me then raise exception 'Kendini arkadaş olarak ekleyemezsin.'; end if;
  select * into f from kd_friends where (user_id = me and friend_id = them) or (user_id = them and friend_id = me);
  if f.user_id is null then
    insert into kd_friends(user_id, friend_id) values (me, them);
  elsif f.status = 'pending' and f.user_id = them then
    update kd_friends set status = 'ok' where user_id = them and friend_id = me;  -- o da seni eklemişti: artık arkadaşsınız
  end if;
  return kd_friends(p_token);
end $$;

create or replace function public.kd_friend_answer(p_token text, p_username text, p_accept boolean) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); them uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into them from kd_users where lower(username) = lower(btrim(coalesce(p_username, '')));
  if p_accept then update kd_friends set status = 'ok' where user_id = them and friend_id = me and status = 'pending';
  else delete from kd_friends where user_id = them and friend_id = me and status = 'pending'; end if;
  return kd_friends(p_token);
end $$;

create or replace function public.kd_friend_remove(p_token text, p_username text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); them uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into them from kd_users where lower(username) = lower(btrim(coalesce(p_username, '')));
  delete from kd_friends where (user_id = me and friend_id = them) or (user_id = them and friend_id = me);
  return kd_friends(p_token);
end $$;

-- =====================================================================
-- KENDİ LİGİNİ KUR: en az 3 kişi, arkadaşlar arasında.
-- Tür: 'pool' (giriş tokenleri ödül havuzuna) ya da 'fun' (her maç oyuncuya 1 token).
-- Kurucu: kaç kez karşılaşılacağı (devre), maç sıklığı ve kadro süresini seçer. Kurmak ücretsiz.
-- =====================================================================
create table if not exists public.kd_leagues (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  owner uuid not null references public.kd_users(id) on delete cascade,
  name text not null,
  status text not null default 'forming',     -- forming | active | done | cancelled
  mode text not null default 'fun',           -- pool | fun
  entry int not null default 0,               -- havuz için giriş tokeni
  split text not null default 'all',          -- all (birinci hepsini alır) | top3 (%60/%30/%10)
  legs int not null default 1,                -- herkes herkesle kaç kez oynar
  tempo text not null default 'gun1',         -- gun1 | gunhep | gun2 | hafta
  time_limit int not null default 600,
  pot int not null default 0,
  started_at timestamptz, ended_at timestamptz,
  final jsonb
);
create table if not exists public.kd_league_members (
  league_id uuid not null references public.kd_leagues(id) on delete cascade,
  user_id uuid not null references public.kd_users(id) on delete cascade,
  status text not null default 'invited',     -- invited | joined | declined | left
  paid int not null default 0,
  created_at timestamptz not null default now(),
  primary key (league_id, user_id)
);
create index if not exists kd_league_members_user on public.kd_league_members (user_id);
alter table public.kd_leagues enable row level security;
alter table public.kd_league_members enable row level security;
revoke all on public.kd_leagues, public.kd_league_members from anon, authenticated;

-- lig maçları kd_matches'te durur: iki taraf da kadrosunu istediği zaman kurar
alter table public.kd_matches alter column inviter_team drop not null;
alter table public.kd_matches add column if not exists inviter_opened_at timestamptz;
alter table public.kd_matches add column if not exists inviter_done_at timestamptz;
alter table public.kd_matches add column if not exists avail_at timestamptz;
alter table public.kd_matches add column if not exists deadline timestamptz;
alter table public.kd_matches add column if not exists lround int;
alter table public.kd_matches add column if not exists inviter_paid boolean not null default false;
alter table public.kd_matches add column if not exists invitee_paid boolean not null default false;
create index if not exists kd_matches_league on public.kd_matches (league_id, lround) where league_id is not null;

-- maç görünümü: lig maçında "açılış" ve soru her oyuncunun kendi tarafına göre
create or replace function public.kd_match_view(m kd_matches, me uuid) returns json
language sql stable security definer set search_path = public, extensions as $$
  select json_build_object(
    'id', m.id, 'created_at', m.created_at, 'status', m.status, 'time_limit', m.time_limit,
    'role', case when m.inviter = me then 'inviter' else 'invitee' end, 'random', m.is_random,
    'league', m.league_id, 'round', m.lround, 'avail_at', m.avail_at, 'deadline', m.deadline,
    'opponent', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'rating', u.rating) from kd_users u
                 where u.id = case when m.inviter = me then m.invitee else m.inviter end),
    'me', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'rating', u.rating) from kd_users u where u.id = me),
    'kisit', case when m.league_id is not null then
                  case when nullif(m.kisit, '') is not null and (m.status in ('judging', 'done')
                       or (case when m.inviter = me then m.inviter_opened_at else m.invitee_opened_at end) is not null) then m.kisit end
                when m.inviter = me or m.invitee_opened_at is not null then m.kisit end,
    'opened_at', case when m.league_id is not null and m.inviter = me then m.inviter_opened_at else m.invitee_opened_at end,
    'my_done', case when m.inviter = me then (m.inviter_team is not null) else (m.invitee_team is not null) end,
    'opp_done', case when m.inviter = me then (m.invitee_team is not null) else (m.inviter_team is not null) end,
    'now', now(),
    'my_team', case when m.inviter = me then m.inviter_team else m.invitee_team end,
    'opp_team', case when m.status in ('judging', 'done') then case when m.inviter = me then m.invitee_team else m.inviter_team end end,
    'inviter_team', case when m.status in ('judging', 'done') then m.inviter_team end,
    'invitee_team', case when m.status in ('judging', 'done') then m.invitee_team end,
    'result', m.result, 'done_at', m.done_at,
    'elo', case when m.elo is not null then case when m.inviter = me then m.elo -> 'inviter' else m.elo -> 'invitee' end end)
$$;

-- davetli/tek kişilik maç listesi lig maçlarını göstermez (onlar lig sayfasında)
create or replace function public.kd_my_matches(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return coalesce((select json_agg(v) from (
    select (kd_match_view(m, me)::jsonb - 'result' - 'inviter_team' - 'invitee_team' - 'opp_team' - 'my_team')
           || jsonb_build_object('score', m.result -> 'score', 'winner', m.result -> 'winner') as v
    from kd_matches m where (m.inviter = me or m.invitee = me) and m.status <> 'declined' and m.league_id is null
    order by m.created_at desc limit 60) x), '[]'::json);
end $$;

-- kadro teslimi: lig maçında kendi tarafın kaydedilir; iki taraf da bitince hakem sırası gelir
create or replace function public.kd_submit_team(p_token text, p_id uuid, p_team jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me) for update;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  if m.league_id is not null then
    if m.status = 'pending' then
      if m.inviter = me and m.inviter_opened_at is not null and m.inviter_team is null then
        update kd_matches set inviter_team = p_team, inviter_done_at = now() where id = m.id returning * into m;
      elsif m.invitee = me and m.invitee_opened_at is not null and m.invitee_team is null then
        update kd_matches set invitee_team = p_team, invitee_done_at = now() where id = m.id returning * into m;
      end if;
      if m.inviter_team is not null and m.invitee_team is not null then
        update kd_matches set status = 'judging' where id = m.id returning * into m;
      end if;
    end if;
    return kd_match_view(m, me);
  end if;
  update kd_matches set invitee_team = p_team, invitee_done_at = now(), status = 'judging'
  where id = p_id and invitee = me and status = 'pending' and invitee_opened_at is not null returning * into m;
  if m.id is null then select * into m from kd_matches where id = p_id and (inviter = me or invitee = me); end if;
  return kd_match_view(m, me);
end $$;

-- puan tablosu: galibiyet 3 puan (beraberlik yok, eşitlikte penaltı var)
create or replace function public.kd_league_table(p_lid uuid) returns jsonb
language sql stable security definer set search_path = public, extensions as $$
  select coalesce(jsonb_agg(t order by t.pts desc, t.av desc, t.ag desc, t.g desc, lower(t.username)), '[]'::jsonb) from (
    select u.username, u.color, u.kit,
      count(x.id) as o,
      count(x.id) filter (where x.w = x.side) as g,
      count(x.id) filter (where x.w is distinct from x.side) as m,
      coalesce(sum(x.gf), 0) as ag, coalesce(sum(x.ga), 0) as yg,
      coalesce(sum(x.gf), 0) - coalesce(sum(x.ga), 0) as av,
      3 * count(x.id) filter (where x.w = x.side) as pts
    from kd_league_members lm join kd_users u on u.id = lm.user_id
    left join lateral (
      select k.id, case when k.inviter = lm.user_id then 0 else 1 end as side,
        case when (k.result ->> 'winner') in ('0', '1') then (k.result ->> 'winner')::int end as w,
        coalesce((k.result -> 'score' ->> (case when k.inviter = lm.user_id then 0 else 1 end))::int, 0) as gf,
        coalesce((k.result -> 'score' ->> (case when k.inviter = lm.user_id then 1 else 0 end))::int, 0) as ga
      from kd_matches k where k.league_id = p_lid and k.status = 'done' and (k.inviter = lm.user_id or k.invitee = lm.user_id)) x on true
    where lm.league_id = p_lid and lm.status = 'joined'
    group by u.username, u.color, u.kit) t
$$;

-- süresi dolan maçlar hükmen biter; bütün maçlar bitince lig kapanır ve ödüller dağıtılır
create or replace function public.kd_league_tick(p_lid uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare l kd_leagues; k kd_matches; tbl jsonb; pay jsonb := '[]'::jsonb; shares int[]; i int; amt int; uid uuid; given int := 0;
begin
  select * into l from kd_leagues where id = p_lid for update;
  if l.id is null or l.status <> 'active' then return; end if;
  for k in select * from kd_matches where league_id = p_lid and status = 'pending' and deadline < now() loop
    update kd_matches set status = 'done', done_at = now(), result =
      case when k.inviter_team is not null and k.invitee_team is null then '{"score":[3,0],"winner":0,"forfeit":true}'::jsonb
           when k.invitee_team is not null and k.inviter_team is null then '{"score":[0,3],"winner":1,"forfeit":true}'::jsonb
           else '{"score":[0,0],"winner":null,"forfeit":"both"}'::jsonb end
    where id = k.id;
  end loop;
  if exists (select 1 from kd_matches where league_id = p_lid and status <> 'done') then return; end if;
  tbl := kd_league_table(p_lid);
  if l.mode = 'pool' and l.pot > 0 then
    shares := case when l.split = 'top3' then array[60, 30, 10] else array[100] end;
    for i in 1 .. least(array_length(shares, 1), jsonb_array_length(tbl)) loop
      amt := case when i = 1 then l.pot - (select coalesce(sum(floor(l.pot * s / 100.0)), 0) from unnest(shares[2:]) s)
                  else floor(l.pot * shares[i] / 100.0) end;
      select id into uid from kd_users where username = tbl -> (i - 1) ->> 'username';
      if amt > 0 and uid is not null then
        update kd_users set tok_bank = tok_bank + amt where id = uid;
        insert into kd_token_log(user_id, delta, kind, note) values (uid, amt, 'lig_odul', l.name);
        pay := pay || jsonb_build_object('username', tbl -> (i - 1) ->> 'username', 'tokens', amt, 'place', i);
      end if;
    end loop;
  end if;
  update kd_leagues set status = 'done', ended_at = now(), final = jsonb_build_object('table', tbl, 'payouts', pay) where id = p_lid;
end $$;

create or replace function public.kd_league_create(p_token text, p_name text, p_mode text, p_entry int, p_split text,
  p_legs int, p_tempo text, p_time int, p_members jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); lid uuid; nm text; uid uuid; n int := 0; ent int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 or length(p_name) > 40 then raise exception 'Lig adı 2-40 harf olmalı.'; end if;
  if p_mode not in ('pool', 'fun') or p_split not in ('all', 'top3') or p_tempo not in ('gun1', 'gunhep', 'gun2', 'hafta') then raise exception 'Seçenekler hatalı.'; end if;
  if p_legs not between 1 and 4 then raise exception 'Devre sayısı 1-4 olmalı.'; end if;
  if p_time not in (300, 600, 1200, 3600) then raise exception 'Kadro süresi hatalı.'; end if;
  ent := case when p_mode = 'pool' then p_entry else 0 end;
  if p_mode = 'pool' and ent not in (5, 10, 20, 50) then raise exception 'Giriş ücreti hatalı.'; end if;
  if jsonb_typeof(p_members) <> 'array' or jsonb_array_length(p_members) < 2 then raise exception 'En az 2 arkadaşını seçmelisin (sen dahil en az 3 kişi).'; end if;
  if jsonb_array_length(p_members) > 9 then raise exception 'Bir ligde en fazla 10 kişi olabilir.'; end if;
  insert into kd_leagues(owner, name, mode, entry, split, legs, tempo, time_limit)
  values (me, btrim(p_name), p_mode, ent, p_split, p_legs, p_tempo, p_time) returning id into lid;
  if ent > 0 then perform kd_spend(me, ent, 'lig_giris', lid::text); update kd_leagues set pot = ent where id = lid; end if;
  insert into kd_league_members(league_id, user_id, status, paid) values (lid, me, 'joined', ent);
  for nm in select jsonb_array_elements_text(p_members) loop
    select id into uid from kd_users where lower(username) = lower(btrim(nm));
    if uid is null or uid = me then continue; end if;
    if not kd_is_friend(me, uid) then raise exception '% arkadaş listende değil.', nm; end if;
    insert into kd_league_members(league_id, user_id) values (lid, uid) on conflict do nothing;
  end loop;
  return json_build_object('id', lid, 'wallet', kd_wallet_of(me));
end $$;

-- davete cevap: katılınca (havuzlu ligde) giriş tokeni havuza girer
create or replace function public.kd_league_answer(p_token text, p_id uuid, p_accept boolean) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues; lm kd_league_members;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into l from kd_leagues where id = p_id for update;
  select * into lm from kd_league_members where league_id = p_id and user_id = me for update;
  if l.id is null or lm.user_id is null then raise exception 'Lig bulunamadı.'; end if;
  if l.status <> 'forming' then raise exception 'Bu lig başladı ya da kapandı.'; end if;
  if lm.status <> 'invited' then return kd_league_get(p_token, p_id); end if;
  if p_accept then
    if l.entry > 0 then perform kd_spend(me, l.entry, 'lig_giris', l.id::text); update kd_leagues set pot = pot + l.entry where id = l.id; end if;
    update kd_league_members set status = 'joined', paid = l.entry where league_id = p_id and user_id = me;
  else
    update kd_league_members set status = 'declined' where league_id = p_id and user_id = me;
  end if;
  return kd_league_get(p_token, p_id);
end $$;

-- lig başlamadan ayrılma ya da kurucunun iptali: giriş tokenleri geri verilir
create or replace function public.kd_league_leave(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues; r record;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into l from kd_leagues where id = p_id for update;
  if l.id is null then raise exception 'Lig bulunamadı.'; end if;
  if l.status <> 'forming' then raise exception 'Lig başladıktan sonra ayrılamazsın.'; end if;
  for r in select * from kd_league_members where league_id = p_id and paid > 0 and (user_id = me or l.owner = me) loop
    update kd_users set tok_bank = tok_bank + r.paid where id = r.user_id;
    insert into kd_token_log(user_id, delta, kind, note) values (r.user_id, r.paid, 'lig_iade', l.name);
    update kd_league_members set paid = 0 where league_id = p_id and user_id = r.user_id;
    update kd_leagues set pot = pot - r.paid where id = p_id;
  end loop;
  if l.owner = me then update kd_leagues set status = 'cancelled' where id = p_id;
  else update kd_league_members set status = 'left' where league_id = p_id and user_id = me; end if;
  return json_build_object('ok', true, 'wallet', kd_wallet_of(me));
end $$;

-- kurucu ligi başlatır: fikstür (herkes herkesle) oluşturulur
create or replace function public.kd_league_start(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues; p uuid[]; n int; r int; i int; leg int; k int; a uuid; b uuid; t0 timestamptz := now();
  win interval; av timestamptz;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into l from kd_leagues where id = p_id for update;
  if l.id is null or l.owner <> me then raise exception 'Ligi sadece kurucusu başlatabilir.'; end if;
  if l.status <> 'forming' then raise exception 'Lig zaten başladı.'; end if;
  select array_agg(user_id order by random()) into p from kd_league_members where league_id = p_id and status = 'joined';
  if coalesce(array_length(p, 1), 0) < 3 then raise exception 'Başlatmak için en az 3 oyuncu katılmış olmalı.'; end if;
  update kd_league_members set status = 'declined' where league_id = p_id and status = 'invited';
  if array_length(p, 1) % 2 = 1 then p := p || null::uuid; end if;
  n := array_length(p, 1);
  win := case l.tempo when 'gun2' then interval '48 hours' when 'hafta' then interval '7 days' else interval '24 hours' end;
  for leg in 0 .. l.legs - 1 loop
    for r in 0 .. n - 2 loop
      k := leg * (n - 1) + r;
      av := case when l.tempo = 'gunhep' then t0 + leg * win else t0 + k * win end;
      for i in 0 .. n / 2 - 1 loop
        a := p[1 + i]; b := p[n - i];
        if a is null or b is null then continue; end if;
        if (leg + r + i) % 2 = 1 then select b, a into a, b; end if;   -- ev sahibi/deplasman dengesi
        insert into kd_matches(inviter, invitee, kisit, time_limit, league_id, lround, avail_at, deadline)
        values (a, b, '', l.time_limit, p_id, k + 1, av, av + win);
      end loop;
      p := array[p[1]] || p[n] || p[2:n - 1];   -- döngüsel kaydırma (ilk oyuncu sabit)
    end loop;
  end loop;
  update kd_leagues set status = 'active', started_at = t0 where id = p_id;
  return kd_league_get(p_token, p_id);
end $$;

create or replace function public.kd_league_get(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if not exists (select 1 from kd_league_members where league_id = p_id and user_id = me) then raise exception 'Lig bulunamadı.'; end if;
  perform kd_league_tick(p_id);
  select * into l from kd_leagues where id = p_id;
  return json_build_object(
    'id', l.id, 'name', l.name, 'status', l.status, 'mode', l.mode, 'entry', l.entry, 'split', l.split, 'legs', l.legs,
    'tempo', l.tempo, 'time_limit', l.time_limit, 'pot', l.pot, 'started_at', l.started_at, 'ended_at', l.ended_at, 'final', l.final,
    'owner', (select username from kd_users where id = l.owner), 'is_owner', l.owner = me, 'now', now(),
    'my_status', (select status from kd_league_members where league_id = p_id and user_id = me),
    'members', (select json_agg(json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'status', lm.status) order by lm.created_at)
                from kd_league_members lm join kd_users u on u.id = lm.user_id where lm.league_id = p_id),
    'table', case when l.status in ('active', 'done') then kd_league_table(p_id) end,
    'matches', (select json_agg(json_build_object('id', k.id, 'round', k.lround, 'avail_at', k.avail_at, 'deadline', k.deadline, 'status', k.status,
                  'home', hu.username, 'away', au.username, 'home_c', json_build_object('color', hu.color, 'kit', hu.kit), 'away_c', json_build_object('color', au.color, 'kit', au.kit),
                  'mine', (k.inviter = me or k.invitee = me), 'side', case when k.inviter = me then 0 when k.invitee = me then 1 end,
                  'home_done', k.inviter_team is not null, 'away_done', k.invitee_team is not null,
                  'my_open', case when k.inviter = me then k.inviter_opened_at when k.invitee = me then k.invitee_opened_at end,
                  'score', k.result -> 'score', 'winner', k.result -> 'winner', 'forfeit', k.result -> 'forfeit') order by k.lround, k.created_at)
                from kd_matches k join kd_users hu on hu.id = k.inviter join kd_users au on au.id = k.invitee where k.league_id = p_id));
end $$;

create or replace function public.kd_my_leagues(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); lid uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  for lid in select l.id from kd_leagues l join kd_league_members lm on lm.league_id = l.id and lm.user_id = me where l.status = 'active' loop
    perform kd_league_tick(lid);
  end loop;
  return coalesce((select json_agg(x order by x.ord, x.created_at desc) from (
    select l.id, l.name, l.status, l.mode, l.entry, l.pot, l.created_at, lm.status as my_status,
      (select username from kd_users where id = l.owner) as owner,
      (select count(*) from kd_league_members z where z.league_id = l.id and z.status = 'joined') as joined,
      (select count(*) from kd_matches k where k.league_id = l.id and k.status = 'pending' and k.avail_at <= now() and k.deadline > now()
         and ((k.inviter = me and k.inviter_team is null) or (k.invitee = me and k.invitee_team is null))) as todo,
      case when lm.status = 'invited' then 0 when l.status = 'active' then 1 when l.status = 'forming' then 2 else 3 end as ord
    from kd_leagues l join kd_league_members lm on lm.league_id = l.id and lm.user_id = me
    where l.status <> 'cancelled' and lm.status in ('invited', 'joined')) x), '[]'::json);
end $$;

-- lig maçını aç: soru o an belli olur (ilk açanın sorusu iki taraf için de geçerli), kadro süren başlar
create or replace function public.kd_league_open(p_token text, p_id uuid, p_kisit text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches; l kd_leagues;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me) and league_id is not null for update;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  if m.status <> 'pending' then return kd_match_view(m, me); end if;
  if (m.inviter = me and m.inviter_opened_at is not null) or (m.invitee = me and m.invitee_opened_at is not null) then return kd_match_view(m, me); end if;
  if m.avail_at > now() then raise exception 'Bu maçın zamanı henüz gelmedi.'; end if;
  if m.deadline < now() then raise exception 'Bu maçın süresi doldu.'; end if;
  select * into l from kd_leagues where id = m.league_id;
  if l.mode = 'fun' then perform kd_spend(me, 1, 'lig_mac', m.id::text); end if;
  if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
  update kd_matches set kisit = case when kisit = '' then p_kisit else kisit end,
    inviter_opened_at = case when inviter = me then now() else inviter_opened_at end,
    invitee_opened_at = case when invitee = me then now() else invitee_opened_at end,
    inviter_paid = inviter_paid or (inviter = me and l.mode = 'fun'), invitee_paid = invitee_paid or (invitee = me and l.mode = 'fun')
  where id = m.id returning * into m;
  return kd_match_view(m, me);
end $$;

-- sonuç kaydı: tek kişilikte puan işlenir, ligde lig ilerler
create or replace function public.kd_save_result(p_token text, p_id uuid, p_result jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(p_result::text) > 60000 then raise exception 'Sonuç çok uzun.'; end if;
  update kd_matches set result = p_result, status = 'done', done_at = now()
  where id = p_id and (inviter = me or invitee = me) and status = 'judging' and result is null returning * into m;
  if m.id is not null and m.is_random then perform kd_rate_match(m.id); end if;
  if m.id is not null and m.league_id is not null then perform kd_league_tick(m.league_id); end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me);
  return kd_match_view(m, me);
end $$;

revoke all on function public.kd_is_friend(uuid, uuid), public.kd_league_table(uuid), public.kd_league_tick(uuid) from public, anon, authenticated;
grant execute on function public.kd_friends(text), public.kd_friend_add(text, text), public.kd_friend_answer(text, text, boolean), public.kd_friend_remove(text, text),
  public.kd_league_answer(text, uuid, boolean), public.kd_league_leave(text, uuid),
  public.kd_league_start(text, uuid), public.kd_league_get(text, uuid), public.kd_my_leagues(text), public.kd_league_open(text, uuid, text) to anon, authenticated;

-- =====================================================================
-- LİG AYARLARI (güncelleme): giriş ücretini ve ödül dağılımını kurucu belirler,
-- en fazla 20 kişi, her lig maçı oyuncu başı 1 token, katılan ligden çıkamaz,
-- lig başladıktan sonra iptal edilemez.
-- =====================================================================
alter table public.kd_leagues add column if not exists prize jsonb;   -- ör. [60,30,10] (yüzde, sıraya göre)
drop function if exists public.kd_league_create(text, text, text, int, text, int, text, int, jsonb);
create or replace function public.kd_league_create(p_token text, p_name text, p_mode text, p_entry int, p_prize jsonb,
  p_legs int, p_tempo text, p_time int, p_members jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); lid uuid; nm text; uid uuid; ent int; pr jsonb; tot int; bad int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 or length(p_name) > 40 then raise exception 'Lig adı 2-40 harf olmalı.'; end if;
  if p_mode not in ('pool', 'fun') or p_tempo not in ('gun1', 'gunhep', 'gun2', 'hafta') then raise exception 'Seçenekler hatalı.'; end if;
  if p_legs not between 1 and 4 then raise exception 'Devre sayısı 1-4 olmalı.'; end if;
  if p_time not in (300, 600, 1200, 3600) then raise exception 'Kadro süresi hatalı.'; end if;
  if jsonb_typeof(p_members) <> 'array' or jsonb_array_length(p_members) < 2 then raise exception 'En az 2 arkadaşını seçmelisin (sen dahil en az 3 kişi).'; end if;
  if jsonb_array_length(p_members) > 19 then raise exception 'Bir ligde en fazla 20 kişi olabilir.'; end if;
  ent := 0; pr := null;
  if p_mode = 'pool' then
    ent := coalesce(p_entry, 0);
    if ent < 1 or ent > 1000 then raise exception 'Giriş ücreti 1 ile 1000 token arasında olmalı.'; end if;
    if jsonb_typeof(p_prize) <> 'array' or jsonb_array_length(p_prize) < 1 or jsonb_array_length(p_prize) > jsonb_array_length(p_members) + 1 then
      raise exception 'Ödül dağılımı hatalı (en az 1, en fazla oyuncu sayısı kadar sıra).'; end if;
    select coalesce(sum(v::int), 0), count(*) filter (where v::int < 1 or v::int > 100) into tot, bad from jsonb_array_elements_text(p_prize) v;
    if tot <> 100 or bad > 0 then raise exception 'Ödül yüzdelerinin toplamı 100 olmalı.'; end if;
    pr := p_prize;
  end if;
  insert into kd_leagues(owner, name, mode, entry, split, prize, legs, tempo, time_limit)
  values (me, btrim(p_name), p_mode, ent, 'custom', pr, p_legs, p_tempo, p_time) returning id into lid;
  if ent > 0 then perform kd_spend(me, ent, 'lig_giris', lid::text); update kd_leagues set pot = ent where id = lid; end if;
  insert into kd_league_members(league_id, user_id, status, paid) values (lid, me, 'joined', ent);
  for nm in select jsonb_array_elements_text(p_members) loop
    select id into uid from kd_users where lower(username) = lower(btrim(nm));
    if uid is null or uid = me then continue; end if;
    if not kd_is_friend(me, uid) then raise exception '% arkadaş listende değil.', nm; end if;
    insert into kd_league_members(league_id, user_id) values (lid, uid) on conflict do nothing;
  end loop;
  return json_build_object('id', lid, 'wallet', kd_wallet_of(me));
end $$;

-- katılan ligden çıkamaz; kurucu yalnızca lig başlamadan iptal edebilir (tokenler geri verilir)
create or replace function public.kd_league_leave(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues; r record;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into l from kd_leagues where id = p_id for update;
  if l.id is null then raise exception 'Lig bulunamadı.'; end if;
  if l.owner <> me then raise exception 'Lige katıldıktan sonra ayrılamazsın.'; end if;
  if l.status <> 'forming' then raise exception 'Lig başladıktan sonra iptal edilemez.'; end if;
  for r in select * from kd_league_members where league_id = p_id and paid > 0 loop
    update kd_users set tok_bank = tok_bank + r.paid where id = r.user_id;
    insert into kd_token_log(user_id, delta, kind, note) values (r.user_id, r.paid, 'lig_iade', l.name);
    update kd_league_members set paid = 0 where league_id = p_id and user_id = r.user_id;
  end loop;
  update kd_leagues set status = 'cancelled', pot = 0 where id = p_id;
  return json_build_object('ok', true, 'wallet', kd_wallet_of(me));
end $$;

-- her lig maçı (iki türde de) oyuncu başı 1 token, maçı açarken
create or replace function public.kd_league_open(p_token text, p_id uuid, p_kisit text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me) and league_id is not null for update;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  if m.status <> 'pending' then return kd_match_view(m, me); end if;
  if (m.inviter = me and m.inviter_opened_at is not null) or (m.invitee = me and m.invitee_opened_at is not null) then return kd_match_view(m, me); end if;
  if m.avail_at > now() then raise exception 'Bu maçın zamanı henüz gelmedi.'; end if;
  if m.deadline < now() then raise exception 'Bu maçın süresi doldu.'; end if;
  if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
  perform kd_spend(me, 1, 'lig_mac', m.id::text);
  update kd_matches set kisit = case when kisit = '' then p_kisit else kisit end,
    inviter_opened_at = case when inviter = me then now() else inviter_opened_at end,
    invitee_opened_at = case when invitee = me then now() else invitee_opened_at end,
    inviter_paid = inviter_paid or inviter = me, invitee_paid = invitee_paid or invitee = me
  where id = m.id returning * into m;
  return kd_match_view(m, me);
end $$;

-- lig bitişi: ödüller kurucunun belirlediği yüzdelere göre (oyuncudan fazla sıra varsa artan pay birinciye)
create or replace function public.kd_league_tick(p_lid uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare l kd_leagues; k kd_matches; tbl jsonb; pay jsonb := '[]'::jsonb; shares int[]; i int; np int; amt int; uid uuid;
begin
  select * into l from kd_leagues where id = p_lid for update;
  if l.id is null or l.status <> 'active' then return; end if;
  for k in select * from kd_matches where league_id = p_lid and status = 'pending' and deadline < now() loop
    update kd_matches set status = 'done', done_at = now(), result =
      case when k.inviter_team is not null and k.invitee_team is null then '{"score":[3,0],"winner":0,"forfeit":true}'::jsonb
           when k.invitee_team is not null and k.inviter_team is null then '{"score":[0,3],"winner":1,"forfeit":true}'::jsonb
           else '{"score":[0,0],"winner":null,"forfeit":"both"}'::jsonb end
    where id = k.id;
  end loop;
  if exists (select 1 from kd_matches where league_id = p_lid and status <> 'done') then return; end if;
  tbl := kd_league_table(p_lid);
  if l.mode = 'pool' and l.pot > 0 then
    if l.prize is not null then select array_agg(v::int order by o) into shares from jsonb_array_elements_text(l.prize) with ordinality t(v, o);
    else shares := case when l.split = 'top3' then array[60, 30, 10] else array[100] end; end if;
    np := least(array_length(shares, 1), jsonb_array_length(tbl));
    for i in 1 .. np loop
      amt := case when i = 1 then l.pot - (select coalesce(sum(floor(l.pot * shares[j] / 100.0)), 0) from generate_series(2, np) j)
                  else floor(l.pot * shares[i] / 100.0) end;
      select id into uid from kd_users where username = tbl -> (i - 1) ->> 'username';
      if amt > 0 and uid is not null then
        update kd_users set tok_bank = tok_bank + amt where id = uid;
        insert into kd_token_log(user_id, delta, kind, note) values (uid, amt, 'lig_odul', l.name);
        pay := pay || jsonb_build_object('username', tbl -> (i - 1) ->> 'username', 'tokens', amt, 'place', i);
      end if;
    end loop;
  end if;
  update kd_leagues set status = 'done', ended_at = now(), final = jsonb_build_object('table', tbl, 'payouts', pay) where id = p_lid;
end $$;

-- lig bilgisine ödül yüzdeleri eklenir
create or replace function public.kd_league_get(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if not exists (select 1 from kd_league_members where league_id = p_id and user_id = me) then raise exception 'Lig bulunamadı.'; end if;
  perform kd_league_tick(p_id);
  select * into l from kd_leagues where id = p_id;
  return json_build_object(
    'id', l.id, 'name', l.name, 'status', l.status, 'mode', l.mode, 'entry', l.entry, 'split', l.split,
    'prize', coalesce(l.prize, case when l.mode = 'pool' then case when l.split = 'top3' then '[60,30,10]'::jsonb else '[100]'::jsonb end end), 'legs', l.legs,
    'tempo', l.tempo, 'time_limit', l.time_limit, 'pot', l.pot, 'started_at', l.started_at, 'ended_at', l.ended_at, 'final', l.final,
    'owner', (select username from kd_users where id = l.owner), 'is_owner', l.owner = me, 'now', now(),
    'my_status', (select status from kd_league_members where league_id = p_id and user_id = me),
    'members', (select json_agg(json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'status', lm.status) order by lm.created_at)
                from kd_league_members lm join kd_users u on u.id = lm.user_id where lm.league_id = p_id),
    'table', case when l.status in ('active', 'done') then kd_league_table(p_id) end,
    'matches', (select json_agg(json_build_object('id', k.id, 'round', k.lround, 'avail_at', k.avail_at, 'deadline', k.deadline, 'status', k.status,
                  'home', hu.username, 'away', au.username, 'home_c', json_build_object('color', hu.color, 'kit', hu.kit), 'away_c', json_build_object('color', au.color, 'kit', au.kit),
                  'mine', (k.inviter = me or k.invitee = me), 'side', case when k.inviter = me then 0 when k.invitee = me then 1 end,
                  'home_done', k.inviter_team is not null, 'away_done', k.invitee_team is not null,
                  'my_open', case when k.inviter = me then k.inviter_opened_at when k.invitee = me then k.invitee_opened_at end,
                  'score', k.result -> 'score', 'winner', k.result -> 'winner', 'forfeit', k.result -> 'forfeit') order by k.lround, k.created_at)
                from kd_matches k join kd_users hu on hu.id = k.inviter join kd_users au on au.id = k.invitee where k.league_id = p_id));
end $$;
grant execute on function public.kd_league_create(text, text, text, int, jsonb, int, text, int, jsonb) to anon, authenticated;

-- =====================================================================
-- MAÇ BAŞTAN OLUŞUR (güncelleme): davet ve tek kişilik maç, kadro kurmaya başlarken açılır.
-- Soru sunucuda sabittir, iki taraf aynı soruyla (gerekirse aynı anda) kurar.
-- Sayfa yenilense ya da menüye dönülse de kadro kurma kaldığı yerden sürer.
-- Süresi bitip 3 dakika içinde teslim edilmeyen kadro boş (amatörler) sayılır.
-- =====================================================================
create or replace function public.kd_both(m kd_matches) returns boolean
language sql immutable as $$ select m.league_id is not null or m.inviter_opened_at is not null $$;

create or replace function public.kd_match_view(m kd_matches, me uuid) returns json
language sql stable security definer set search_path = public, extensions as $$
  select json_build_object(
    'id', m.id, 'created_at', m.created_at, 'status', m.status, 'time_limit', m.time_limit,
    'role', case when m.inviter = me then 'inviter' else 'invitee' end, 'random', m.is_random,
    'league', m.league_id, 'round', m.lround, 'avail_at', m.avail_at, 'deadline', m.deadline, 'both', kd_both(m),
    'opponent', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'rating', u.rating) from kd_users u
                 where u.id = case when m.inviter = me then m.invitee else m.inviter end),
    'me', (select json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'rating', u.rating) from kd_users u where u.id = me),
    'kisit', case when m.league_id is not null then
                  case when nullif(m.kisit, '') is not null and (m.status in ('judging', 'done')
                       or (case when m.inviter = me then m.inviter_opened_at else m.invitee_opened_at end) is not null) then m.kisit end
                when m.inviter = me or m.invitee_opened_at is not null then m.kisit end,
    'opened_at', case when m.league_id is not null and m.inviter = me then m.inviter_opened_at else m.invitee_opened_at end,
    'my_opened_at', case when m.inviter = me then m.inviter_opened_at else m.invitee_opened_at end,
    'my_done', case when m.inviter = me then (m.inviter_team is not null) else (m.invitee_team is not null) end,
    'opp_done', case when m.inviter = me then (m.invitee_team is not null) else (m.inviter_team is not null) end,
    'now', now(),
    'my_team', case when m.inviter = me then m.inviter_team else m.invitee_team end,
    'opp_team', case when m.status in ('judging', 'done') then case when m.inviter = me then m.invitee_team else m.inviter_team end end,
    'inviter_team', case when m.status in ('judging', 'done') then m.inviter_team end,
    'invitee_team', case when m.status in ('judging', 'done') then m.invitee_team end,
    'result', m.result, 'done_at', m.done_at,
    'elo', case when m.elo is not null then case when m.inviter = me then m.elo -> 'inviter' else m.elo -> 'invitee' end end)
$$;

-- süresi geçen yarım kadrolar boş sayılır (lig dışı, süreli maçlar)
create or replace function public.kd_expire_for(p_uid uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare empty jsonb := '{"form":"4-4-2","players":[]}'::jsonb;
begin
  update kd_matches set inviter_team = empty, inviter_done_at = now()
  where (inviter = p_uid or invitee = p_uid) and league_id is null and status = 'pending' and time_limit > 0
    and inviter_opened_at is not null and inviter_team is null and inviter_opened_at + make_interval(secs => time_limit + 180) < now();
  update kd_matches set invitee_team = empty, invitee_done_at = now()
  where (inviter = p_uid or invitee = p_uid) and league_id is null and status = 'pending' and time_limit > 0
    and invitee_opened_at is not null and invitee_team is null and invitee_opened_at + make_interval(secs => time_limit + 180) < now();
  update kd_matches set status = 'judging'
  where (inviter = p_uid or invitee = p_uid) and league_id is null and status = 'pending' and inviter_team is not null and invitee_team is not null;
end $$;

-- davet: kadro verilmezse maç hemen açılır ve kurucunun süresi başlar
create or replace function public.kd_create_invite(p_token text, p_opponent text, p_time int, p_kisit text, p_team jsonb default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); opp uuid; m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into opp from kd_users where lower(username) = lower(btrim(coalesce(p_opponent, '')));
  if opp is null then raise exception 'Böyle bir kullanıcı yok.'; end if;
  if opp = me then raise exception 'Kendine davet atamazsın.'; end if;
  if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
  if p_team is not null and length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  perform kd_spend(me, 2, 'davet', p_opponent);  -- davet atmak 2 token
  insert into kd_matches(inviter, invitee, kisit, time_limit, inviter_team, inviter_opened_at)
  values (me, opp, p_kisit, greatest(0, least(coalesce(p_time, 0), 3600)), p_team, case when p_team is null then now() end) returning * into m;
  return json_build_object('id', m.id, 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
end $$;

create or replace function public.kd_random_create(p_token text, p_time int, p_kisit text, p_team jsonb default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
  if p_team is not null and length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  if (select count(*) from kd_matches where inviter = me and is_random and invitee is null and status = 'pending') >= 3 then
    raise exception 'Zaten rakip bekleyen 3 maçın var. Biri eşleşince yenisini açabilirsin.';
  end if;
  perform kd_spend(me, 1, 'tek_kisilik', null);
  insert into kd_matches(inviter, invitee, kisit, time_limit, inviter_team, is_random, inviter_opened_at)
  values (me, null, p_kisit, greatest(0, least(coalesce(p_time, 0), 3600)), p_team, true, case when p_team is null then now() end) returning * into m;
  return json_build_object('id', m.id, 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
end $$;

-- kadro teslimi: iki taraflı maçta kendi tarafın kaydedilir; ikisi de bitince hakem sırası
create or replace function public.kd_submit_team(p_token text, p_id uuid, p_team jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(p_team::text) > 6000 then raise exception 'Kadro çok uzun.'; end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me) for update;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  if kd_both(m) then
    if m.status = 'pending' then
      if m.inviter = me and m.inviter_opened_at is not null and m.inviter_team is null then
        update kd_matches set inviter_team = p_team, inviter_done_at = now() where id = m.id returning * into m;
      elsif m.invitee = me and m.invitee_opened_at is not null and m.invitee_team is null then
        update kd_matches set invitee_team = p_team, invitee_done_at = now() where id = m.id returning * into m;
      end if;
      if m.inviter_team is not null and m.invitee_team is not null then
        update kd_matches set status = 'judging' where id = m.id returning * into m;
      end if;
    end if;
    return kd_match_view(m, me);
  end if;
  update kd_matches set invitee_team = p_team, invitee_done_at = now(), status = 'judging'
  where id = p_id and invitee = me and status = 'pending' and invitee_opened_at is not null returning * into m;
  if m.id is null then select * into m from kd_matches where id = p_id and (inviter = me or invitee = me); end if;
  return kd_match_view(m, me);
end $$;

create or replace function public.kd_my_matches(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_expire_for(me);
  return coalesce((select json_agg(v) from (
    select (kd_match_view(m, me)::jsonb - 'result' - 'inviter_team' - 'invitee_team' - 'opp_team' - 'my_team')
           || jsonb_build_object('score', m.result -> 'score', 'winner', m.result -> 'winner') as v
    from kd_matches m where (m.inviter = me or m.invitee = me) and m.status <> 'declined' and m.league_id is null
    order by m.created_at desc limit 60) x), '[]'::json);
end $$;

create or replace function public.kd_get_match(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_expire_for(me);
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me);
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  return kd_match_view(m, me);
end $$;

-- yarım kalan kadro (her türden maç): sayfa yenilenince kaldığın yerden devam etmek için
create or replace function public.kd_my_building(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_expire_for(me);
  return coalesce((select json_agg(kd_match_view(m, me) order by coalesce(m.inviter_opened_at, m.invitee_opened_at) desc) from kd_matches m
    where m.status = 'pending' and ((m.inviter = me and m.inviter_opened_at is not null and m.inviter_team is null)
       or (m.invitee = me and m.invitee_opened_at is not null and m.invitee_team is null))
      and (m.league_id is null or m.deadline > now())), '[]'::json);
end $$;

revoke all on function public.kd_expire_for(uuid) from public, anon, authenticated;
grant execute on function public.kd_my_building(text) to anon, authenticated;

-- =====================================================================
-- SORU ZORLUĞU (güncelleme): lig kurucusu Kolay / Orta / Uzman / Karışık seçer
-- =====================================================================
alter table public.kd_leagues add column if not exists level text not null default 'karisik';
drop function if exists public.kd_league_create(text, text, text, int, jsonb, int, text, int, jsonb);
create or replace function public.kd_league_create(p_token text, p_name text, p_mode text, p_entry int, p_prize jsonb,
  p_legs int, p_tempo text, p_time int, p_members jsonb, p_level text default 'karisik') returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); lid uuid; nm text; uid uuid; ent int; pr jsonb; tot int; bad int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 or length(p_name) > 40 then raise exception 'Lig adı 2-40 harf olmalı.'; end if;
  if p_mode not in ('pool', 'fun') or p_tempo not in ('gun1', 'gunhep', 'gun2', 'hafta') then raise exception 'Seçenekler hatalı.'; end if;
  if p_legs not between 1 and 4 then raise exception 'Devre sayısı 1-4 olmalı.'; end if;
  if p_time not in (300, 600, 1200, 3600) then raise exception 'Kadro süresi hatalı.'; end if;
  if jsonb_typeof(p_members) <> 'array' or jsonb_array_length(p_members) < 2 then raise exception 'En az 2 arkadaşını seçmelisin (sen dahil en az 3 kişi).'; end if;
  if jsonb_array_length(p_members) > 19 then raise exception 'Bir ligde en fazla 20 kişi olabilir.'; end if;
  if coalesce(p_level, 'karisik') not in ('kolay', 'orta', 'uzman', 'karisik') then raise exception 'Zorluk hatalı.'; end if;
  ent := 0; pr := null;
  if p_mode = 'pool' then
    ent := coalesce(p_entry, 0);
    if ent < 1 or ent > 1000 then raise exception 'Giriş ücreti 1 ile 1000 token arasında olmalı.'; end if;
    if jsonb_typeof(p_prize) <> 'array' or jsonb_array_length(p_prize) < 1 or jsonb_array_length(p_prize) > jsonb_array_length(p_members) + 1 then
      raise exception 'Ödül dağılımı hatalı (en az 1, en fazla oyuncu sayısı kadar sıra).'; end if;
    select coalesce(sum(v::int), 0), count(*) filter (where v::int < 1 or v::int > 100) into tot, bad from jsonb_array_elements_text(p_prize) v;
    if tot <> 100 or bad > 0 then raise exception 'Ödül yüzdelerinin toplamı 100 olmalı.'; end if;
    pr := p_prize;
  end if;
  insert into kd_leagues(owner, name, mode, entry, split, prize, legs, tempo, time_limit, level)
  values (me, btrim(p_name), p_mode, ent, 'custom', pr, p_legs, p_tempo, p_time, coalesce(p_level, 'karisik')) returning id into lid;
  if ent > 0 then perform kd_spend(me, ent, 'lig_giris', lid::text); update kd_leagues set pot = ent where id = lid; end if;
  insert into kd_league_members(league_id, user_id, status, paid) values (lid, me, 'joined', ent);
  for nm in select jsonb_array_elements_text(p_members) loop
    select id into uid from kd_users where lower(username) = lower(btrim(nm));
    if uid is null or uid = me then continue; end if;
    if not kd_is_friend(me, uid) then raise exception '% arkadaş listende değil.', nm; end if;
    insert into kd_league_members(league_id, user_id) values (lid, uid) on conflict do nothing;
  end loop;
  return json_build_object('id', lid, 'wallet', kd_wallet_of(me));
end $$;

create or replace function public.kd_league_get(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if not exists (select 1 from kd_league_members where league_id = p_id and user_id = me) then raise exception 'Lig bulunamadı.'; end if;
  perform kd_league_tick(p_id);
  select * into l from kd_leagues where id = p_id;
  return json_build_object(
    'id', l.id, 'name', l.name, 'status', l.status, 'mode', l.mode, 'entry', l.entry, 'split', l.split,
    'prize', coalesce(l.prize, case when l.mode = 'pool' then case when l.split = 'top3' then '[60,30,10]'::jsonb else '[100]'::jsonb end end), 'legs', l.legs,
    'tempo', l.tempo, 'level', l.level, 'time_limit', l.time_limit, 'pot', l.pot, 'started_at', l.started_at, 'ended_at', l.ended_at, 'final', l.final,
    'owner', (select username from kd_users where id = l.owner), 'is_owner', l.owner = me, 'now', now(),
    'my_status', (select status from kd_league_members where league_id = p_id and user_id = me),
    'members', (select json_agg(json_build_object('username', u.username, 'color', u.color, 'kit', u.kit, 'status', lm.status) order by lm.created_at)
                from kd_league_members lm join kd_users u on u.id = lm.user_id where lm.league_id = p_id),
    'table', case when l.status in ('active', 'done') then kd_league_table(p_id) end,
    'matches', (select json_agg(json_build_object('id', k.id, 'round', k.lround, 'avail_at', k.avail_at, 'deadline', k.deadline, 'status', k.status,
                  'home', hu.username, 'away', au.username, 'home_c', json_build_object('color', hu.color, 'kit', hu.kit), 'away_c', json_build_object('color', au.color, 'kit', au.kit),
                  'mine', (k.inviter = me or k.invitee = me), 'side', case when k.inviter = me then 0 when k.invitee = me then 1 end,
                  'home_done', k.inviter_team is not null, 'away_done', k.invitee_team is not null,
                  'my_open', case when k.inviter = me then k.inviter_opened_at when k.invitee = me then k.invitee_opened_at end,
                  'score', k.result -> 'score', 'winner', k.result -> 'winner', 'forfeit', k.result -> 'forfeit') order by k.lround, k.created_at)
                from kd_matches k join kd_users hu on hu.id = k.inviter join kd_users au on au.id = k.invitee where k.league_id = p_id));
end $$;
grant execute on function public.kd_league_create(text, text, text, int, jsonb, int, text, int, jsonb, text) to anon, authenticated;

-- =====================================================================
-- TEK KİŞİLİK ARAMA (güncelleme): "Oyun bul" 30 sn rakip arar. Aramaya başlar başlamaz
-- maç bileti açılır ve diğer arayanlar onu görüp katılabilir. 30 sn içinde kimse gelmezse
-- kadro kurulmaya başlanır, bu sırada da maç katılmaya açıktır.
-- İZLENDİ İŞARETİ: biten maçta kimin izlediği tutulur.
-- =====================================================================
alter table public.kd_matches add column if not exists inviter_seen boolean not null default false;
alter table public.kd_matches add column if not exists invitee_seen boolean not null default false;

create or replace function public.kd_both(m kd_matches) returns boolean
language sql immutable as $$ select m.league_id is not null or m.inviter_opened_at is not null or (m.is_random and m.inviter_team is null) $$;

-- eski, terk edilmiş arama biletlerini kapatır (kurucu 2 dakikadır kadroya başlamadıysa ve kimse katılmadıysa)
create or replace function public.kd_random_cleanup() returns void
language plpgsql security definer set search_path = public, extensions as $$
declare r record;
begin
  for r in select * from kd_matches where is_random and invitee is null and status = 'pending' and inviter_opened_at is null
           and inviter_team is null and created_at < now() - interval '2 minutes' for update skip locked loop
    update kd_users set tok_bank = tok_bank + 1 where id = r.inviter;
    insert into kd_token_log(user_id, delta, kind, note) values (r.inviter, 1, 'tek_kisilik_iade', r.id::text);
    delete from kd_matches where id = r.id;
  end loop;
end $$;

-- ara: önce uygun bir rakip maçına katıl; yoksa kendi biletini aç (ya da var olanı döndür)
create or replace function public.kd_random_seek(p_token text, p_time int, p_kisit text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches; mine kd_matches; myr int; tl int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform pg_advisory_xact_lock(424242);
  perform kd_random_cleanup();
  select rating into myr from kd_users where id = me;
  -- benim biletim (henüz kadroya başlamadığım) birine eşleştiyse
  select * into mine from kd_matches where inviter = me and is_random and status = 'pending' and inviter_team is null
    and inviter_opened_at is null order by created_at desc limit 1;
  if mine.id is not null and mine.invitee is not null then
    return json_build_object('state', 'matched', 'match', kd_match_view(mine, me), 'wallet', kd_wallet_of(me));
  end if;
  -- başkasının açık maçı
  select k.* into m from kd_matches k join kd_users u on u.id = k.inviter
  where k.is_random and k.invitee is null and k.status = 'pending' and k.inviter <> me
    and (coalesce(p_time, 0) = 0 or k.time_limit = p_time)
    and abs(u.rating - myr) <= 200 + 25 * extract(epoch from now() - k.created_at) / 60
    and (select count(*) from kd_matches x where x.is_random and x.invitee_opened_at is not null
         and ((x.inviter = me and x.invitee = k.inviter) or (x.inviter = k.inviter and x.invitee = me))
         and (x.invitee_opened_at at time zone 'Europe/Istanbul')::date = kd_today()) < 2
  order by abs(u.rating - myr), k.created_at limit 1 for update of k skip locked;
  if m.id is not null then
    if mine.id is not null then   -- kendi biletimi kapat, tokenini iade et
      update kd_users set tok_bank = tok_bank + 1 where id = me;
      insert into kd_token_log(user_id, delta, kind, note) values (me, 1, 'tek_kisilik_iade', mine.id::text);
      delete from kd_matches where id = mine.id;
    end if;
    perform kd_spend(me, 1, 'tek_kisilik', m.id::text);
    update kd_matches set invitee = me, invitee_opened_at = now() where id = m.id returning * into m;
    return json_build_object('state', 'joined', 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
  end if;
  if mine.id is null then
    if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
    if (select count(*) from kd_matches where inviter = me and is_random and invitee is null and status = 'pending') >= 3 then
      raise exception 'Zaten rakip bekleyen 3 maçın var. Biri eşleşince yenisini açabilirsin.';
    end if;
    tl := case when coalesce(p_time, 0) in (300, 1200, 3600) then p_time else 300 end;
    perform kd_spend(me, 1, 'tek_kisilik', null);
    insert into kd_matches(inviter, invitee, kisit, time_limit, is_random) values (me, null, p_kisit, tl, true) returning * into mine;
  end if;
  return json_build_object('state', 'waiting', 'match', kd_match_view(mine, me), 'wallet', kd_wallet_of(me));
end $$;

-- 30 sn doldu ya da rakip geldi: kurucu kadroya başlar (süresi o an başlar)
create or replace function public.kd_random_begin(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  update kd_matches set inviter_opened_at = coalesce(inviter_opened_at, now())
  where id = p_id and inviter = me and is_random and status = 'pending' returning * into m;
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  return kd_match_view(m, me);
end $$;

-- aramadan vazgeç: kimse katılmadıysa bilet kapanır, token geri verilir
create or replace function public.kd_random_cancel(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform pg_advisory_xact_lock(424242);
  select * into m from kd_matches where id = p_id and inviter = me and is_random and invitee is null and inviter_opened_at is null and inviter_team is null and status = 'pending';
  if m.id is not null then
    update kd_users set tok_bank = tok_bank + 1 where id = me;
    insert into kd_token_log(user_id, delta, kind, note) values (me, 1, 'tek_kisilik_iade', m.id::text);
    delete from kd_matches where id = m.id;
    return json_build_object('cancelled', true, 'wallet', kd_wallet_of(me));
  end if;
  return json_build_object('cancelled', false, 'wallet', kd_wallet_of(me));
end $$;

-- izlendi işareti
create or replace function public.kd_mark_seen(p_token text, p_id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  update kd_matches set inviter_seen = inviter_seen or inviter = me, invitee_seen = invitee_seen or invitee = me
  where id = p_id and (inviter = me or invitee = me) and status = 'done';
end $$;

-- süresi geçen yarım kadrolar; kurucusu hiç başlamayan ama rakibi katılmış tek kişilik maç da dahil
create or replace function public.kd_expire_for(p_uid uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare empty jsonb := '{"form":"4-4-2","players":[]}'::jsonb;
begin
  update kd_matches set inviter_team = empty, inviter_done_at = now()
  where (inviter = p_uid or invitee = p_uid) and league_id is null and status = 'pending' and time_limit > 0 and inviter_team is null
    and ((inviter_opened_at is not null and inviter_opened_at + make_interval(secs => time_limit + 180) < now())
      or (is_random and inviter_opened_at is null and invitee_opened_at is not null and invitee_opened_at + make_interval(secs => time_limit + 240) < now()));
  update kd_matches set invitee_team = empty, invitee_done_at = now()
  where (inviter = p_uid or invitee = p_uid) and league_id is null and status = 'pending' and time_limit > 0
    and invitee_opened_at is not null and invitee_team is null and invitee_opened_at + make_interval(secs => time_limit + 180) < now();
  update kd_matches set status = 'judging'
  where (inviter = p_uid or invitee = p_uid) and league_id is null and status = 'pending' and inviter_team is not null and invitee_team is not null;
end $$;

-- yarım kadrolar: rakibi gelmiş ama kurucusu henüz başlamamış tek kişilik maç da listelenir
create or replace function public.kd_my_building(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_expire_for(me);
  return coalesce((select json_agg(kd_match_view(m, me) order by coalesce(m.inviter_opened_at, m.invitee_opened_at) desc) from kd_matches m
    where m.status = 'pending' and ((m.inviter = me and m.inviter_team is null and (m.inviter_opened_at is not null or (m.is_random and m.invitee is not null)))
       or (m.invitee = me and m.invitee_opened_at is not null and m.invitee_team is null))
      and (m.league_id is null or m.deadline > now())), '[]'::json);
end $$;

-- liste: izlendi bilgisiyle
create or replace function public.kd_my_matches(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_expire_for(me);
  return coalesce((select json_agg(v) from (
    select (kd_match_view(m, me)::jsonb - 'result' - 'inviter_team' - 'invitee_team' - 'opp_team' - 'my_team')
           || jsonb_build_object('score', m.result -> 'score', 'winner', m.result -> 'winner',
                'seen', case when m.inviter = me then m.inviter_seen else m.invitee_seen end) as v
    from kd_matches m where (m.inviter = me or m.invitee = me) and m.status <> 'declined' and m.league_id is null
      and not (m.is_random and m.inviter = me and m.invitee is null and m.inviter_opened_at is null and m.inviter_team is null)
    order by m.created_at desc limit 80) x), '[]'::json);
end $$;

revoke all on function public.kd_random_cleanup() from public, anon, authenticated;
grant execute on function public.kd_random_seek(text, int, text), public.kd_random_begin(text, uuid), public.kd_random_cancel(text, uuid), public.kd_mark_seen(text, uuid) to anon, authenticated;

-- =====================================================================
-- ÇEVRİMİÇİ ARKADAŞLAR: uygulama açıkken her 45 sn'de bir kd_ping çağrılır;
-- son 90 sn içinde görülen arkadaş "çevrimiçi" sayılır.
-- =====================================================================
alter table public.kd_users add column if not exists last_seen timestamptz;

create or replace function public.kd_ping(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  update kd_users set last_seen = now() where id = me;
  return json_build_object(
    'online', (select count(*) from kd_friends f join kd_users u on u.id = case when f.user_id = me then f.friend_id else f.user_id end
               where f.status = 'ok' and (f.user_id = me or f.friend_id = me) and u.last_seen > now() - interval '90 seconds'),
    'requests', (select count(*) from kd_friends f where f.status = 'pending' and f.friend_id = me));
end $$;

create or replace function public.kd_friends(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  update kd_users set last_seen = now() where id = me;
  return json_build_object(
    'friends', coalesce((select json_agg(x order by x.online desc, lower(x.username)) from (
       select u.username, u.color, u.kit, u.rating, u.last_seen, coalesce(u.last_seen > now() - interval '90 seconds', false) as online
       from kd_friends f join kd_users u on u.id = case when f.user_id = me then f.friend_id else f.user_id end
       where f.status = 'ok' and (f.user_id = me or f.friend_id = me)) x), '[]'::json),
    'incoming', coalesce((select json_agg(x) from (
       select u.username, u.color, u.kit from kd_friends f join kd_users u on u.id = f.user_id
       where f.status = 'pending' and f.friend_id = me order by f.created_at desc) x), '[]'::json),
    'outgoing', coalesce((select json_agg(x) from (
       select u.username, u.color, u.kit from kd_friends f join kd_users u on u.id = f.friend_id
       where f.status = 'pending' and f.user_id = me order by f.created_at desc) x), '[]'::json),
    'now', now());
end $$;

grant execute on function public.kd_ping(text) to anon, authenticated;

-- yalnızca fonksiyonlar herkese açık
revoke all on function public.kd_uid(text), public.kd_new_session(uuid), public.kd_profile(kd_users), public.kd_match_view(kd_matches, uuid) from public, anon, authenticated;
revoke all on function public.kd_refresh_tokens(uuid), public.kd_wallet_of(uuid), public.kd_spend(uuid, int, text, text) from public, anon, authenticated;
grant execute on function public.kd_register(text, text, text), public.kd_login(text, text), public.kd_logout(text), public.kd_me(text),
  public.kd_update_profile(text, text, text, text), public.kd_change_password(text, text, text), public.kd_find_users(text, text),
  public.kd_recent_opponents(text), public.kd_create_invite(text, text, int, text, jsonb), public.kd_my_matches(text),
  public.kd_get_match(text, uuid), public.kd_open_invite(text, uuid), public.kd_decline(text, uuid),
  public.kd_submit_team(text, uuid, jsonb), public.kd_save_result(text, uuid, jsonb),
  public.kd_random_join(text, int), public.kd_random_create(text, int, text, jsonb),
  public.kd_wallet(text), public.kd_ad_start(text), public.kd_ad_reward(text), public.kd_buy_tokens(text, int), public.kd_joker(text, int), public.kd_buy_premium(text, text), public.kd_leaderboard(text) to anon, authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- DORUK (zor seviye bot): Tek Kişilik aramasında 10 sn içinde eşleşme yoksa,
-- günde oyuncu başına en fazla 1 kez maçı Doruk alır. Kadrosunu oyunun veri tabanıyla
-- arayan oyuncunun cihazı kurar ve maç açılırken birlikte kaydedilir.
-- Doruk'la giriş yapılamaz, arkadaş eklenemez, davet ya da lige çağrılamaz.
-- =====================================================================
alter table public.kd_users add column if not exists is_bot boolean not null default false;
alter table public.kd_users add column if not exists doruk_day date;

do $$
begin
  if exists (select 1 from public.kd_users where lower(username) = 'doruk' and not is_bot) then
    raise exception '"Doruk" kullanıcı adını gerçek bir üye almış. Claude''a haber ver.';
  end if;
  if not exists (select 1 from public.kd_users where lower(username) = 'doruk') then
    insert into public.kd_users(username, pass_hash, color, kit, is_bot, rating)
    values ('Doruk', extensions.crypt(gen_random_uuid()::text || clock_timestamp()::text, extensions.gen_salt('bf')), '#1565c0', 'serit_beyaz', true, 1150);
  end if;
end $$;

create or replace function public.kd_no_bot() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if tg_table_name = 'kd_friends' then
    if exists (select 1 from kd_users where is_bot and id in (new.user_id, new.friend_id)) then raise exception 'Bu kullanıcı arkadaş olarak eklenemez.'; end if;
  elsif tg_table_name = 'kd_league_members' then
    if exists (select 1 from kd_users where is_bot and id = new.user_id) then raise exception 'Bu kullanıcı lige çağrılamaz.'; end if;
  elsif tg_table_name = 'kd_matches' then
    if not new.is_random and exists (select 1 from kd_users where is_bot and id = new.invitee) then raise exception 'Bu kullanıcıya davet atılamaz.'; end if;
  end if;
  return new;
end $$;
drop trigger if exists kd_no_bot on public.kd_friends;
create trigger kd_no_bot before insert on public.kd_friends for each row execute function public.kd_no_bot();
drop trigger if exists kd_no_bot on public.kd_league_members;
create trigger kd_no_bot before insert on public.kd_league_members for each row execute function public.kd_no_bot();
drop trigger if exists kd_no_bot on public.kd_matches;
create trigger kd_no_bot before insert on public.kd_matches for each row execute function public.kd_no_bot();

create or replace function public.kd_find_users(p_token text, p_q text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return coalesce((select json_agg(x) from (
    select username, color, kit from kd_users
    where id <> me and not is_bot and lower(username) like lower(btrim(coalesce(p_q, ''))) || '%' and length(btrim(coalesce(p_q, ''))) >= 1
    order by length(username), username limit 8) x), '[]'::json);
end $$;

-- 10 sn doldu, kimse gelmedi: bugün Doruk'la oynamadıysa maçı Doruk alır (kadrosu hemen kaydedilir)
create or replace function public.kd_random_bot(p_token text, p_id uuid, p_team jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); bot uuid; m kd_matches;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform pg_advisory_xact_lock(424242);
  select id into bot from kd_users where is_bot and lower(username) = 'doruk';
  if bot is null or bot = me then return json_build_object('ok', false); end if;
  if (select doruk_day from kd_users where id = me) is not distinct from kd_today() then return json_build_object('ok', false, 'used', true); end if;
  if p_team is null or length(p_team::text) > 6000 or jsonb_typeof(p_team -> 'players') <> 'array'
     or jsonb_array_length(p_team -> 'players') <> 11 then return json_build_object('ok', false); end if;
  update kd_matches set invitee = bot, invitee_opened_at = now(), invitee_team = p_team,
    invitee_done_at = now() + make_interval(secs => 60 + floor(random() * 150)::int), inviter_opened_at = now()
  where id = p_id and inviter = me and is_random and invitee is null and status = 'pending'
    and inviter_team is null and inviter_opened_at is null returning * into m;
  if m.id is null then return json_build_object('ok', false); end if;
  update kd_users set doruk_day = kd_today() where id = me;
  return json_build_object('ok', true, 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
end $$;
grant execute on function public.kd_random_bot(text, uuid, jsonb) to anon, authenticated;
revoke all on function public.kd_no_bot() from public, anon, authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- LİG SEANSLARI (güncelleme): maçlar 12 ya da 24 saatte bir "seans" halinde açılır.
-- tempo 's<saat>_1' = her seansta 1 maç, 's<saat>_all' = her seansta herkesle 1'er maç (saat 1-72; 12, 24 ya da özel).
-- Lig başlayınca bütün seansların maçları oluşturulur, seans saati gelince hazırda bekler.
-- Seans bitene kadar kurulmayan kadro hükmen 3-0 kaybeder. Eski ligler (gun1, gunhep, gun2, hafta) aynen sürer.
-- =====================================================================
create or replace function public.kd_league_create(p_token text, p_name text, p_mode text, p_entry int, p_prize jsonb,
  p_legs int, p_tempo text, p_time int, p_members jsonb, p_level text default 'karisik') returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); lid uuid; nm text; uid uuid; ent int; pr jsonb; tot int; bad int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 or length(p_name) > 40 then raise exception 'Lig adı 2-40 harf olmalı.'; end if;
  if p_mode not in ('pool', 'fun') or (p_tempo not in ('gun1', 'gunhep', 'gun2', 'hafta') and (p_tempo !~ '^s[0-9]{1,2}_(1|all)$' or substring(p_tempo from '^s([0-9]+)_')::int not between 1 and 72)) then raise exception 'Seçenekler hatalı.'; end if;
  if p_legs not between 1 and 10 then raise exception 'Herkes herkesle 1-10 maç oynayabilir.'; end if;
  if p_time not in (300, 600, 1200, 3600) then raise exception 'Kadro süresi hatalı.'; end if;
  if jsonb_typeof(p_members) <> 'array' or jsonb_array_length(p_members) < 2 then raise exception 'En az 2 arkadaşını seçmelisin (sen dahil en az 3 kişi).'; end if;
  if jsonb_array_length(p_members) > 19 then raise exception 'Bir ligde en fazla 20 kişi olabilir.'; end if;
  if coalesce(p_level, 'karisik') not in ('kolay', 'orta', 'uzman', 'karisik') then raise exception 'Zorluk hatalı.'; end if;
  ent := 0; pr := null;
  if p_mode = 'pool' then
    ent := coalesce(p_entry, 0);
    if ent < 1 or ent > 1000 then raise exception 'Giriş ücreti 1 ile 1000 token arasında olmalı.'; end if;
    if jsonb_typeof(p_prize) <> 'array' or jsonb_array_length(p_prize) < 1 or jsonb_array_length(p_prize) > jsonb_array_length(p_members) + 1 then
      raise exception 'Ödül dağılımı hatalı (en az 1, en fazla oyuncu sayısı kadar sıra).'; end if;
    select coalesce(sum(v::int), 0), count(*) filter (where v::int < 1 or v::int > 100) into tot, bad from jsonb_array_elements_text(p_prize) v;
    if tot <> 100 or bad > 0 then raise exception 'Ödül yüzdelerinin toplamı 100 olmalı.'; end if;
    pr := p_prize;
  end if;
  insert into kd_leagues(owner, name, mode, entry, split, prize, legs, tempo, time_limit, level)
  values (me, btrim(p_name), p_mode, ent, 'custom', pr, p_legs, p_tempo, p_time, coalesce(p_level, 'karisik')) returning id into lid;
  if ent > 0 then perform kd_spend(me, ent, 'lig_giris', lid::text); update kd_leagues set pot = ent where id = lid; end if;
  insert into kd_league_members(league_id, user_id, status, paid) values (lid, me, 'joined', ent);
  for nm in select jsonb_array_elements_text(p_members) loop
    select id into uid from kd_users where lower(username) = lower(btrim(nm));
    if uid is null or uid = me then continue; end if;
    if not kd_is_friend(me, uid) then raise exception '% arkadaş listende değil.', nm; end if;
    insert into kd_league_members(league_id, user_id) values (lid, uid) on conflict do nothing;
  end loop;
  return json_build_object('id', lid, 'wallet', kd_wallet_of(me));
end $$;

create or replace function public.kd_league_start(p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); l kd_leagues; p uuid[]; n int; r int; i int; leg int; k int; a uuid; b uuid; t0 timestamptz := now();
  win interval; av timestamptz;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into l from kd_leagues where id = p_id for update;
  if l.id is null or l.owner <> me then raise exception 'Ligi sadece kurucusu başlatabilir.'; end if;
  if l.status <> 'forming' then raise exception 'Lig zaten başladı.'; end if;
  select array_agg(user_id order by random()) into p from kd_league_members where league_id = p_id and status = 'joined';
  if coalesce(array_length(p, 1), 0) < 3 then raise exception 'Başlatmak için en az 3 oyuncu katılmış olmalı.'; end if;
  update kd_league_members set status = 'declined' where league_id = p_id and status = 'invited';
  if array_length(p, 1) % 2 = 1 then p := p || null::uuid; end if;
  n := array_length(p, 1);
  win := case when l.tempo ~ '^s[0-9]+_' then make_interval(hours => substring(l.tempo from '^s([0-9]+)_')::int)
              when l.tempo = 'gun2' then interval '48 hours' when l.tempo = 'hafta' then interval '7 days' else interval '24 hours' end;
  for leg in 0 .. l.legs - 1 loop
    for r in 0 .. n - 2 loop
      k := leg * (n - 1) + r;
      av := case when (l.tempo = 'gunhep' or l.tempo like 's%\_all') then t0 + leg * win else t0 + k * win end;
      for i in 0 .. n / 2 - 1 loop
        a := p[1 + i]; b := p[n - i];
        if a is null or b is null then continue; end if;
        if (leg + r + i) % 2 = 1 then select b, a into a, b; end if;
        insert into kd_matches(inviter, invitee, kisit, time_limit, league_id, lround, avail_at, deadline)
        values (a, b, '', l.time_limit, p_id, k + 1, av, av + win);
      end loop;
      p := array[p[1]] || p[n] || p[2:n - 1];
    end loop;
  end loop;
  update kd_leagues set status = 'active', started_at = t0 where id = p_id;
  return kd_league_get(p_token, p_id);
end $$;

-- Liglerim listesi: seansta açmadığın maç sayısı (need = gereken token) ve sıradaki seans
create or replace function public.kd_my_leagues(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); lid uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  for lid in select l.id from kd_leagues l join kd_league_members lm on lm.league_id = l.id and lm.user_id = me where l.status = 'active' loop
    perform kd_league_tick(lid);
  end loop;
  return coalesce((select json_agg(x order by x.ord, x.created_at desc) from (
    select l.id, l.name, l.status, l.mode, l.entry, l.pot, l.tempo, l.created_at, lm.status as my_status,
      (select username from kd_users where id = l.owner) as owner,
      (select count(*) from kd_league_members z where z.league_id = l.id and z.status = 'joined') as joined,
      (select count(*) from kd_matches k where k.league_id = l.id and k.status = 'pending' and k.avail_at <= now() and k.deadline > now()
         and ((k.inviter = me and k.inviter_team is null) or (k.invitee = me and k.invitee_team is null))) as todo,
      (select count(*) from kd_matches k where k.league_id = l.id and k.status = 'pending' and k.avail_at <= now() and k.deadline > now()
         and ((k.inviter = me and k.inviter_opened_at is null) or (k.invitee = me and k.invitee_opened_at is null))) as need,
      (select min(k.deadline) from kd_matches k where k.league_id = l.id and k.status = 'pending' and k.avail_at <= now() and k.deadline > now()
         and (k.inviter = me or k.invitee = me)) as sess_end,
      (select min(k.avail_at) from kd_matches k where k.league_id = l.id and k.avail_at > now() and (k.inviter = me or k.invitee = me)) as next_at,
      case when lm.status = 'invited' then 0 when l.status = 'active' then 1 when l.status = 'forming' then 2 else 3 end as ord
    from kd_leagues l join kd_league_members lm on lm.league_id = l.id and lm.user_id = me
    where l.status <> 'cancelled' and lm.status in ('invited', 'joined')) x), '[]'::json);
end $$;
grant execute on function public.kd_league_create(text, text, text, int, jsonb, int, text, int, jsonb, text) to anon, authenticated;
grant execute on function public.kd_league_start(text, uuid), public.kd_my_leagues(text) to anon, authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- BÖLGE (Türkiye / İngiltere) — Tek Kişilik eşleşmesi kendi bölgende olur
-- Türk sürümündekiler Türklerle, İngilizce (Premier Lig) sürümündekiler kendi aralarında eşleşir,
-- çünkü iki sürümün soru havuzları farklı. Arkadaş daveti ve ligler bölgeden bağımsızdır.
-- Uygulama, Tek Kişilik araması başlamadan önce kd_set_region ile bölgeyi bildirir.
-- =====================================================================
alter table public.kd_users add column if not exists region text not null default 'tr';

create or replace function public.kd_set_region(p_token text, p_region text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_region not in ('tr', 'uk') then raise exception 'Bölge hatalı.'; end if;
  update kd_users set region = p_region where id = me;
  return json_build_object('region', p_region);
end $$;
grant execute on function public.kd_set_region(text, text) to anon, authenticated;

create or replace function public.kd_random_seek(p_token text, p_time int, p_kisit text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); m kd_matches; mine kd_matches; myr int; tl int; myreg text;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform pg_advisory_xact_lock(424242);
  perform kd_random_cleanup();
  select rating, coalesce(region, 'tr') into myr, myreg from kd_users where id = me;
  -- benim biletim (henüz kadroya başlamadığım) birine eşleştiyse
  select * into mine from kd_matches where inviter = me and is_random and status = 'pending' and inviter_team is null
    and inviter_opened_at is null order by created_at desc limit 1;
  if mine.id is not null and mine.invitee is not null then
    return json_build_object('state', 'matched', 'match', kd_match_view(mine, me), 'wallet', kd_wallet_of(me));
  end if;
  -- başkasının açık maçı
  select k.* into m from kd_matches k join kd_users u on u.id = k.inviter
  where k.is_random and k.invitee is null and k.status = 'pending' and k.inviter <> me
    and coalesce(u.region, 'tr') = myreg
    and (coalesce(p_time, 0) = 0 or k.time_limit = p_time)
    and abs(u.rating - myr) <= 200 + 25 * extract(epoch from now() - k.created_at) / 60
    and (select count(*) from kd_matches x where x.is_random and x.invitee_opened_at is not null
         and ((x.inviter = me and x.invitee = k.inviter) or (x.inviter = k.inviter and x.invitee = me))
         and (x.invitee_opened_at at time zone 'Europe/Istanbul')::date = kd_today()) < 2
  order by abs(u.rating - myr), k.created_at limit 1 for update of k skip locked;
  if m.id is not null then
    if mine.id is not null then   -- kendi biletimi kapat, tokenini iade et
      update kd_users set tok_bank = tok_bank + 1 where id = me;
      insert into kd_token_log(user_id, delta, kind, note) values (me, 1, 'tek_kisilik_iade', mine.id::text);
      delete from kd_matches where id = mine.id;
    end if;
    perform kd_spend(me, 1, 'tek_kisilik', m.id::text);
    update kd_matches set invitee = me, invitee_opened_at = now() where id = m.id returning * into m;
    return json_build_object('state', 'joined', 'match', kd_match_view(m, me), 'wallet', kd_wallet_of(me));
  end if;
  if mine.id is null then
    if length(coalesce(p_kisit, '')) < 5 or length(p_kisit) > 400 then raise exception 'Kısıt hatalı.'; end if;
    if (select count(*) from kd_matches where inviter = me and is_random and invitee is null and status = 'pending') >= 3 then
      raise exception 'Zaten rakip bekleyen 3 maçın var. Biri eşleşince yenisini açabilirsin.';
    end if;
    tl := case when coalesce(p_time, 0) in (300, 1200, 3600) then p_time else 300 end;
    perform kd_spend(me, 1, 'tek_kisilik', null);
    insert into kd_matches(inviter, invitee, kisit, time_limit, is_random) values (me, null, p_kisit, tl, true) returning * into mine;
  end if;
  return json_build_object('state', 'waiting', 'match', kd_match_view(mine, me), 'wallet', kd_wallet_of(me));
end $$;

-- Türkiye ve İngiltere sürümündeki oyuncular hiçbir şekilde eşleşmez:
-- Tek Kişilik, arkadaş daveti ve lig davetleri yalnızca aynı bölgedeki oyuncular arasında olur.
create or replace function public.kd_region_guard_match() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.invitee is not null and new.inviter is not null and
     (select coalesce(region, 'tr') from kd_users where id = new.inviter) <> (select coalesce(region, 'tr') from kd_users where id = new.invitee) then
    raise exception 'Bu oyuncu oyunun başka bir ülke sürümünde (Türkiye / İngiltere). Farklı sürümdeki oyuncularla oynayamazsın.';
  end if;
  return new;
end $$;
drop trigger if exists kd_region_guard on public.kd_matches;
create trigger kd_region_guard before insert or update of invitee on public.kd_matches
  for each row execute function public.kd_region_guard_match();

create or replace function public.kd_region_guard_league() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if (select coalesce(u.region, 'tr') from kd_leagues l join kd_users u on u.id = l.owner where l.id = new.league_id)
     <> (select coalesce(region, 'tr') from kd_users where id = new.user_id) then
    raise exception 'Bu oyuncu oyunun başka bir ülke sürümünde (Türkiye / İngiltere). Farklı sürümdeki oyuncularla oynayamazsın.';
  end if;
  return new;
end $$;
drop trigger if exists kd_region_guard on public.kd_league_members;
create trigger kd_region_guard before insert on public.kd_league_members
  for each row execute function public.kd_region_guard_league();
