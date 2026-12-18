-- Kadro Düellosu: DESTEK (geri bildirim) + JETON ÖDÜLLÜ DAVET
-- Supabase > SQL Editor'e yapıştırıp "Run" demen yeterli. Birden fazla çalıştırmak zarar vermez.
-- Eski oyun sürümünü bozmaz: sadece yeni tablo ve fonksiyon ekler.
--
-- DAVET KURALLARI (rakamlar tek yerde: kd_ref_rules)
--  • Her oyuncunun davet kodu kendi kullanıcı adıdır. Davet linki: <site>/?davet=<kullanıcı adı>
--  • Yeni oyuncu kayıt olurken (ya da hesap açtıktan sonraki 3 gün içinde, ilk maçından önce) kodu girer.
--  • Yeni oyuncu ilk GERÇEK maçını bitirince (iki kadro da kurulmuş, hükmen değil):
--      davet eden +10 token, yeni gelen +5 token alır (kalıcı token, ertesi güne geçer).
--  • Suistimale karşı: kendini davet edemezsin; senden sonra açılmış hesabı davet edebilirsin;
--    aynı internet bağlantısından (aynı IP) açılmış hesaplar ödül almaz; davet eden günde en çok 3,
--    toplamda en çok 30 ödül alır (günlük sınırı aşan ödül ertesi gün verilir).
--  • IP adresi saklanmaz; yalnızca geri çevrilemeyen bir özeti (hash) saklanır.

-- ---- IP özeti (gizli tuz ile)
create table if not exists public.kd_config (k text primary key, v text not null);
alter table public.kd_config enable row level security;
revoke all on public.kd_config from anon, authenticated;
insert into public.kd_config(k, v) values ('ip_salt', encode(extensions.gen_random_bytes(16), 'hex')) on conflict (k) do nothing;

create or replace function public.kd_ip_hash() returns text
language plpgsql stable security definer set search_path = public, extensions as $$
declare h json; ip text; s text;
begin
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then return null; end;
  if h is null then return null; end if;
  ip := coalesce(nullif(btrim(h ->> 'cf-connecting-ip'), ''), nullif(btrim(split_part(coalesce(h ->> 'x-forwarded-for', ''), ',', 1)), ''), nullif(btrim(h ->> 'x-real-ip'), ''));
  if ip is null then return null; end if;
  select v into s from kd_config where k = 'ip_salt';
  return substr(encode(digest(coalesce(s, '') || ':' || ip, 'sha256'), 'hex'), 1, 24);
end $$;
revoke all on function public.kd_ip_hash() from public, anon, authenticated;

-- her girişte (oturum açılınca) bağlantının özeti not edilir
alter table public.kd_sessions add column if not exists ip_hash text;
alter table public.kd_sessions alter column ip_hash set default public.kd_ip_hash();
create index if not exists kd_sessions_ip on public.kd_sessions (ip_hash);

-- ---- DAVET
create or replace function public.kd_ref_rules() returns json
language sql immutable as $$
  select json_build_object('inviter', 10, 'newcomer', 5, 'daily', 3, 'total', 30, 'days', 3)
$$;
grant execute on function public.kd_ref_rules() to anon, authenticated;

create table if not exists public.kd_referrals (
  referred uuid primary key references public.kd_users(id) on delete cascade,
  referrer uuid not null references public.kd_users(id) on delete cascade,
  created_at timestamptz not null default now(),
  status text not null default 'bekliyor',      -- bekliyor | odendi | engellendi
  reason text,                                  -- ayni_ag | toplam_sinir | silinmis
  paid_at timestamptz,
  ip_hash text
);
create index if not exists kd_referrals_referrer on public.kd_referrals (referrer, created_at desc);
alter table public.kd_referrals enable row level security;
revoke all on public.kd_referrals from anon, authenticated;

-- bu oyuncu gerçek bir maç bitirdi mi? (iki kadro da var, hükmen değil)
create or replace function public.kd_ref_played(p_uid uuid) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from kd_matches k where (k.inviter = p_uid or k.invitee = p_uid) and k.status = 'done'
    and k.inviter_team is not null and k.invitee_team is not null and k.invitee is not null
    and coalesce(k.result ->> 'forfeit', '') in ('', 'false'))
$$;
revoke all on function public.kd_ref_played(uuid) from public, anon, authenticated;

-- ödülü vermeyi dene (koşullar tutmuyorsa bekler ya da engellenir)
create or replace function public.kd_ref_try(p_referred uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare r kd_referrals; rl json := kd_ref_rules(); a int; b int; nday int; ntot int; rn text; nn text;
begin
  select * into r from kd_referrals where referred = p_referred and status = 'bekliyor' for update;
  if r.referred is null then return 'yok'; end if;
  if not kd_ref_played(p_referred) then return 'bekliyor'; end if;
  select username into rn from kd_users where id = r.referrer;
  select username into nn from kd_users where id = r.referred;
  if rn is null or nn is null or lower(rn) like 'silinmis%' or lower(nn) like 'silinmis%' then
    update kd_referrals set status = 'engellendi', reason = 'silinmis' where referred = r.referred; return 'engellendi'; end if;
  -- aynı internet bağlantısı: iki hesabın herhangi bir girişi aynı yerdense ödül yok
  if exists (select 1 from kd_sessions x join kd_sessions y on x.ip_hash = y.ip_hash
               where x.user_id = r.referred and y.user_id = r.referrer and x.ip_hash is not null)
     or (r.ip_hash is not null and exists (select 1 from kd_sessions y where y.user_id = r.referrer and y.ip_hash = r.ip_hash)) then
    update kd_referrals set status = 'engellendi', reason = 'ayni_ag' where referred = r.referred; return 'engellendi'; end if;
  select count(*) filter (where (paid_at at time zone 'Europe/Istanbul')::date = kd_today()), count(*)
    into nday, ntot from kd_referrals where referrer = r.referrer and status = 'odendi';
  if ntot >= (rl ->> 'total')::int then
    update kd_referrals set status = 'engellendi', reason = 'toplam_sinir' where referred = r.referred; return 'engellendi'; end if;
  if nday >= (rl ->> 'daily')::int then return 'bekliyor'; end if; -- ertesi gün verilir
  a := (rl ->> 'inviter')::int; b := (rl ->> 'newcomer')::int;
  update kd_users set tok_bank = tok_bank + a where id = r.referrer;
  update kd_users set tok_bank = tok_bank + b where id = r.referred;
  insert into kd_token_log(user_id, delta, kind, note) values
    (r.referrer, a, 'davet_odulu', nn || ' davetinle geldi ve ilk maçını oynadı'),
    (r.referred, b, 'davet_hosgeldin', rn || ' seni davet etti');
  update kd_referrals set status = 'odendi', paid_at = now(), reason = null where referred = r.referred;
  return 'odendi';
end $$;
revoke all on function public.kd_ref_try(uuid) from public, anon, authenticated;

-- maç bitince iki oyuncu için de dene (hata olsa bile maç kaydı asla bozulmaz)
create or replace function public.kd_ref_on_match() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.status = 'done' and old.status is distinct from 'done' then
    begin
      if new.inviter is not null then perform kd_ref_try(new.inviter); end if;
      if new.invitee is not null then perform kd_ref_try(new.invitee); end if;
    exception when others then null; end;
  end if;
  return new;
end $$;
revoke all on function public.kd_ref_on_match() from public, anon, authenticated;
drop trigger if exists kd_ref_on_match on public.kd_matches;
create trigger kd_ref_on_match after update of status on public.kd_matches for each row execute function public.kd_ref_on_match();

-- davet ekranı bilgileri (açılınca bekleyen ödüller de tekrar denenir)
create or replace function public.kd_ref_info(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); u kd_users; x record; rl json := kd_ref_rules(); mine json; lst json; paid int; earned int;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_ref_try(me);
  for x in select referred from kd_referrals where referrer = me and status = 'bekliyor' limit 50 loop perform kd_ref_try(x.referred); end loop;
  select * into u from kd_users where id = me;
  select json_build_object('username', k.username, 'status', r.status) into mine
    from kd_referrals r join kd_users k on k.id = r.referrer where r.referred = me;
  select coalesce(json_agg(json_build_object('username', k.username, 'color', k.color, 'kit', k.kit, 'status', r.status, 'reason', r.reason,
           'at', r.created_at) order by r.created_at desc), '[]'::json)
    into lst from (select * from kd_referrals where referrer = me order by created_at desc limit 50) r join kd_users k on k.id = r.referred;
  select count(*) into paid from kd_referrals where referrer = me and status = 'odendi';
  earned := paid * (rl ->> 'inviter')::int;
  return json_build_object('code', u.username, 'rules', rl, 'list', lst, 'paid', paid, 'earned', earned, 'mine', mine,
    'can_claim', mine is null and u.created_at > now() - make_interval(days => (rl ->> 'days')::int) and not kd_ref_played(me));
end $$;
revoke all on function public.kd_ref_info(text) from public;
grant execute on function public.kd_ref_info(text) to anon, authenticated;

-- davet kodunu gir
create or replace function public.kd_ref_claim(p_token text, p_code text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); u kd_users; r kd_users; c text := btrim(coalesce(p_code, '')); rl json := kd_ref_rules();
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  c := regexp_replace(c, '^@', '');
  if c = '' then raise exception 'Davet kodunu yaz.'; end if;
  select * into u from kd_users where id = me for update;
  if exists (select 1 from kd_referrals where referred = me) then raise exception 'Zaten bir davet kodu kullandın.'; end if;
  select * into r from kd_users where lower(username) = lower(c);
  if r.id is null or lower(r.username) like 'silinmis%' then raise exception 'Bu davet kodu bulunamadı. Arkadaşının kullanıcı adını aynen yaz.'; end if;
  if r.id = me then raise exception 'Kendi davet kodunu kullanamazsın.'; end if;
  if u.created_at < now() - make_interval(days => (rl ->> 'days')::int) then raise exception 'Davet kodu yalnızca hesap açıldıktan sonraki % gün içinde girilebilir.', (rl ->> 'days'); end if;
  if kd_ref_played(me) then raise exception 'Davet kodu ilk maçından önce girilmeli.'; end if;
  if r.created_at >= u.created_at then raise exception 'Bu davet kodu kullanılamaz (senden sonra açılmış bir hesap).'; end if;
  insert into kd_referrals(referred, referrer, ip_hash) values (me, r.id, kd_ip_hash());
  return kd_ref_info(p_token);
end $$;
revoke all on function public.kd_ref_claim(text, text) from public;
grant execute on function public.kd_ref_claim(text, text) to anon, authenticated;

-- ---- DESTEK: oyuncuların mesajları (Supabase > Table Editor > kd_feedback tablosundan okunur)
create table if not exists public.kd_feedback (
  id bigserial primary key,
  created_at timestamptz not null default now(),
  user_id uuid references public.kd_users(id) on delete set null,
  username text,
  kind text not null,              -- hata | oneri | soru | diger
  message text not null,
  contact text,
  info text,                       -- oyun sürümü / bölge / cihaz özeti
  ip_hash text,
  status text not null default 'yeni'   -- yeni | okundu | cevaplandi (elle değiştirilir)
);
create index if not exists kd_feedback_time on public.kd_feedback (created_at desc);
alter table public.kd_feedback enable row level security;
revoke all on public.kd_feedback from anon, authenticated;

create or replace function public.kd_send_feedback(p_token text, p_kind text, p_message text, p_contact text default null, p_info text default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid; nm text; ip text := kd_ip_hash(); m text := btrim(coalesce(p_message, '')); k text := coalesce(p_kind, 'diger'); n int;
begin
  if p_token is not null and p_token <> '' then me := kd_uid(p_token); end if;
  if me is not null then select username into nm from kd_users where id = me; end if;
  if k not in ('hata', 'oneri', 'soru', 'diger') then k := 'diger'; end if;
  if length(m) < 5 then raise exception 'Mesajın çok kısa.'; end if;
  if length(m) > 2000 then raise exception 'Mesajın en fazla 2000 karakter olabilir.'; end if;
  if length(coalesce(p_contact, '')) > 120 then raise exception 'İletişim bilgisi çok uzun.'; end if;
  select count(*) into n from kd_feedback where created_at > now() - interval '1 day'
    and ((me is not null and user_id = me) or (ip is not null and ip_hash = ip));
  if n >= 5 then raise exception 'Bugün çok mesaj gönderdin. Yarın tekrar yazabilirsin.'; end if;
  select count(*) into n from kd_feedback where created_at > now() - interval '1 minute';
  if n >= 30 then raise exception 'Şu an çok yoğunuz, birazdan tekrar dene.'; end if;
  insert into kd_feedback(user_id, username, kind, message, contact, info, ip_hash)
    values (me, nm, k, m, nullif(btrim(coalesce(p_contact, '')), ''), left(coalesce(p_info, ''), 300), ip);
  return json_build_object('ok', true);
end $$;
revoke all on function public.kd_send_feedback(text, text, text, text, text) from public;
grant execute on function public.kd_send_feedback(text, text, text, text, text) to anon, authenticated;

notify pgrst, 'reload schema';
