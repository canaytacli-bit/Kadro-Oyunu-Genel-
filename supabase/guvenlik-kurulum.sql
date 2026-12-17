-- =====================================================================
-- GÜVENLİK KURULUMU (yayın öncesi). Supabase > SQL Editor'e yapıştır, "Run" de.
-- Birden fazla çalıştırmak zarar vermez. EN SONDA çıkan "judge_secret" kodunu kopyala:
-- Vercel > Settings > Environment Variables > JUDGE_SECRET olarak ekle (Preview ve Production).
--  1) Maç sonucunu artık telefon yazamaz; sadece sunucu hakemi (api/judge.js) gizli kodla yazar.
--  2) Deneme satın alma (bedava token / premium) kapatıldı. Gerçek ödeme gelince sunucu doğrulamasıyla açılacak.
--  3) Doruk botu çağrısı kapatıldı (bot zaten kapalıydı; kadrosunu telefon gönderiyordu).
--  4) Oturumlar 60 gün sonra biter; yeni şifreler en az 6 karakter.
--  5) Ödül havuzlu lig kurulamaz (yalnızca eğlencesine lig).
--  6) "Hesabımı sil": kullanıcı adı, e-posta, şifre, oturumlar ve arkadaşlıklar silinir; eski maç kayıtlarında "silinmiş oyuncu" görünür.
-- =====================================================================

-- ---- 1) sunucu hakemi
create table if not exists public.kd_config (k text primary key, v text not null);
alter table public.kd_config enable row level security;
revoke all on public.kd_config from anon, authenticated;
insert into public.kd_config(k, v) values ('judge_secret', encode(extensions.gen_random_bytes(24), 'hex')) on conflict (k) do nothing;

create or replace function public.kd_judge_ok(p_secret text) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select coalesce(length(p_secret) >= 32 and exists (select 1 from kd_config where k = 'judge_secret' and v = p_secret), false)
$$;

-- hakemin ihtiyacı olan maç bilgisi (sadece maçın oyuncularından biri isteyebilir)
create or replace function public.kd_judge_load(p_secret text, p_token text, p_id uuid) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid; m kd_matches; ni text; ne text; reg text;
begin
  if not kd_judge_ok(p_secret) then raise exception 'Yetkisiz.'; end if;
  me := kd_uid(p_token);
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me);
  if m.id is null then raise exception 'Maç bulunamadı.'; end if;
  if m.status <> 'judging' or m.result is not null then return json_build_object('ready', false, 'view', kd_match_view(m, me)); end if;
  select username, coalesce(region, 'tr') into ni, reg from kd_users where id = m.inviter;
  select username into ne from kd_users where id = m.invitee;
  return json_build_object('ready', true, 'id', m.id, 'kisit', m.kisit, 'random', m.is_random, 'region', reg,
    'inviter_team', m.inviter_team, 'invitee_team', m.invitee_team, 'inviter_name', ni, 'invitee_name', ne);
end $$;

-- hakem sonucu kaydeder (ilk kayıt geçerli, sonradan değişmez)
create or replace function public.kd_judge_save(p_secret text, p_token text, p_id uuid, p_result jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid; m kd_matches;
begin
  if not kd_judge_ok(p_secret) then raise exception 'Yetkisiz.'; end if;
  me := kd_uid(p_token);
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_result is null or length(p_result::text) > 60000 or (p_result ->> 'winner') not in ('0', '1') then raise exception 'Sonuç hatalı.'; end if;
  update kd_matches set result = p_result, status = 'done', done_at = now()
  where id = p_id and (inviter = me or invitee = me) and status = 'judging' and result is null returning * into m;
  if m.id is not null and m.is_random then perform kd_rate_match(m.id); end if;
  if m.id is not null and m.league_id is not null then perform kd_league_tick(m.league_id); end if;
  select * into m from kd_matches where id = p_id and (inviter = me or invitee = me);
  return kd_match_view(m, me);
end $$;

revoke all on function public.kd_judge_ok(text) from public, anon, authenticated;
revoke all on function public.kd_judge_load(text, text, uuid), public.kd_judge_save(text, text, uuid, jsonb) from public;
grant execute on function public.kd_judge_load(text, text, uuid), public.kd_judge_save(text, text, uuid, jsonb) to anon, authenticated;
-- telefonun sonucu kendisinin yazdığı eski yol kapandı
revoke all on function public.kd_save_result(text, uuid, jsonb) from public, anon, authenticated;

-- ---- 2) deneme satın alma kapalı (Google Play ödemesi + sunucu doğrulaması gelince yeniden açılacak)
revoke all on function public.kd_buy_tokens(text, int) from public, anon, authenticated;
revoke all on function public.kd_buy_premium(text, text) from public, anon, authenticated;

-- ---- 3) Doruk botu kapalı
do $$ begin
  revoke all on function public.kd_random_bot(text, uuid, jsonb) from public, anon, authenticated;
exception when undefined_function then null; end $$;

-- ---- 4) oturum süresi (60 gün) ve şifre uzunluğu
create or replace function public.kd_uid(p_token text) returns uuid
language sql stable security definer set search_path = public, extensions as $$
  select user_id from kd_sessions where token = p_token and created_at > now() - interval '60 days'
$$;
revoke all on function public.kd_uid(text) from public, anon, authenticated;
delete from public.kd_sessions where created_at < now() - interval '60 days';

create or replace function public.kd_register(p_username text, p_password text, p_email text default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users; n text := btrim(coalesce(p_username, ''));
begin
  if n !~ '^[A-Za-z0-9_.çğıöşüÇĞİÖŞÜ]{3,20}$' then raise exception 'Kullanıcı adı 3-20 harf/rakam olmalı (boşluk yok).'; end if;
  if lower(n) like 'silinmis%' then raise exception 'Bu kullanıcı adı alınmış.'; end if;
  if length(coalesce(p_password, '')) < 6 then raise exception 'Şifre en az 6 karakter olmalı.'; end if;
  if length(p_password) > 72 then raise exception 'Şifre en fazla 72 karakter olabilir.'; end if;
  if exists (select 1 from kd_users where lower(username) = lower(n)) then raise exception 'Bu kullanıcı adı alınmış.'; end if;
  insert into kd_users(username, pass_hash, email) values (n, crypt(p_password, gen_salt('bf')), nullif(btrim(coalesce(p_email, '')), ''))
  returning * into u;
  return json_build_object('token', kd_new_session(u.id), 'user', kd_profile(u));
end $$;
grant execute on function public.kd_register(text, text, text) to anon, authenticated;

-- ---- 5) yalnızca eğlencesine lig
create or replace function public.kd_no_pool() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.mode = 'pool' or coalesce(new.entry, 0) > 0 then raise exception 'Ödül havuzlu lig şimdilik kapalı. Eğlencesine lig kurabilirsin.'; end if;
  return new;
end $$;
revoke all on function public.kd_no_pool() from public, anon, authenticated;
drop trigger if exists kd_no_pool on public.kd_leagues;
create trigger kd_no_pool before insert on public.kd_leagues for each row execute function public.kd_no_pool();

-- ---- 6) hesabımı sil (onay için kullanıcı adını yazar)
create or replace function public.kd_delete_account(p_token text, p_confirm text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); u kd_users;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into u from kd_users where id = me for update;
  if lower(btrim(coalesce(p_confirm, ''))) <> lower(u.username) then raise exception 'Onay için kullanıcı adını aynen yaz.'; end if;
  -- başlamamış ligler ve bekleyen maçlar: kurduğu başlamamış ligler silinir, rakip bekleyen maçları iptal olur
  delete from kd_leagues where owner = me and status = 'forming';
  delete from kd_league_members m using kd_leagues l where m.league_id = l.id and m.user_id = me and l.status = 'forming';
  delete from kd_matches where (inviter = me or invitee = me) and status = 'pending' and league_id is null;
  delete from kd_friends where user_id = me or friend_id = me;
  delete from kd_sessions where user_id = me;
  update kd_users set username = 'silinmis_' || substr(replace(id::text, '-', ''), 1, 10),
    pass_hash = crypt(encode(gen_random_bytes(24), 'hex'), gen_salt('bf')), email = null,
    tok_gift = 0, tok_bank = 0, premium_until = null where id = me;
  insert into kd_token_log(user_id, delta, kind, note) values (me, 0, 'hesap_silindi', 'Kullanıcı hesabını sildi');
  return json_build_object('ok', true);
end $$;
revoke all on function public.kd_delete_account(text, text) from public;
grant execute on function public.kd_delete_account(text, text) to anon, authenticated;

notify pgrst, 'reload schema';
-- Aşağıdaki kodu kopyala ve Vercel'de JUDGE_SECRET olarak ekle:
select v as judge_secret from public.kd_config where k = 'judge_secret';
