-- =====================================================================
-- JOKER + PREMIUM + YENİ TOKEN EKONOMİSİ (17 Aralık)
-- 1) Günlük hediye: herkese her gün 10 token (devretmez; deneme dönemindeki 100 biter).
-- 2) Market paketleri: Türkiye 5/10/25/50/100 token (1 token = 1 TL),
--    İngiltere 25/50/125/250/500 token (25 token = 1 £). Ödeme hâlâ DENEME (para çekilmez).
-- 3) Premium (DENEME ödeme): TR 299 TL / İngiltere 19,99 £, 1 yıl; her gün 50 hediye token.
-- 4) Joker: kadro kurarken boş mevkiye uygun futbolcu yazdırmak. Aynı kadroda 1., 2., 3. joker 1, 2, 3 token.
-- Supabase > SQL Editor'de bir kez çalıştırın. Tekrar çalıştırmak zararsızdır.
-- =====================================================================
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

create or replace function public.kd_buy_tokens(p_token text, p_amount int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_amount not in (5, 10, 25, 50, 100, 125, 250, 500) then raise exception 'Böyle bir paket yok.'; end if;
  update kd_users set tok_bank = tok_bank + p_amount where id = me;
  insert into kd_token_log(user_id, delta, kind, note) values (me, p_amount, 'satin_alma_deneme', p_amount || ' token (deneme, para çekilmedi)');
  return kd_wallet_of(me);
end $$;

-- joker: istenen ücreti (1., 2., 3. joker için 1, 2, 3 ...) önce hediye, sonra kalıcı tokenlerden düşer
create or replace function public.kd_joker(p_token text, p_cost int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_cost is null or p_cost < 1 or p_cost > 11 then raise exception 'Joker ücreti hatalı.'; end if;
  perform kd_spend(me, p_cost, 'joker', p_cost || '. joker');
  return kd_wallet_of(me);
end $$;
-- premium satın alma (DENEME: para çekilmez). Süre varsa üstüne eklenir; bugünkü hediye hemen 50'ye tamamlanır.
create or replace function public.kd_buy_premium(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  perform kd_refresh_tokens(me);
  update kd_users set premium_until = greatest(coalesce(premium_until, now()), now()) + make_interval(days => kd_premium_days()),
    tok_gift = greatest(tok_gift, kd_gift_premium()) where id = me;
  insert into kd_token_log(user_id, delta, kind, note) values (me, 0, 'premium_deneme', 'Premium 1 yıl (deneme, para çekilmedi)');
  return kd_wallet_of(me);
end $$;
revoke all on function public.kd_joker(text, int), public.kd_buy_premium(text) from public;
grant execute on function public.kd_joker(text, int), public.kd_buy_premium(text) to anon, authenticated;
notify pgrst, 'reload schema';
