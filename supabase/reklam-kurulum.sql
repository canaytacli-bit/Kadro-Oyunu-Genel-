-- =====================================================================
-- ÖDÜLLÜ REKLAM: SUNUCU DOĞRULAMALI JETON (Supabase > SQL Editor'de bir kez çalıştır)
-- Birden fazla çalıştırmak zarar vermez. Önce guvenlik-kurulum.sql çalışmış olmalı (kd_judge_ok).
-- 1) kd_ad_start: oyuncu video açınca tek kullanımlık kod (nonce) üretir. Uygulama bu kodu reklama ekler.
-- 2) kd_ad_ssv: SADECE sunucu (/api/reklam) çağırabilir. Google "video izlendi" deyince bu kodun sahibine +2 jeton verir.
--    Aynı reklam (transaction_id) iki kez jeton vermez. Günde en fazla 20 video.
-- 3) Eski kd_ad_reward kapatılır: telefon artık kendi kendine jeton alamaz.
-- NOT: Bu SQL çalışınca web sürümündeki deneme videosu jeton vermez (video jetonu sadece Android uygulamasında).
-- =====================================================================
alter table public.kd_users add column if not exists ad_nonce text;
create unique index if not exists kd_users_ad_nonce on public.kd_users (ad_nonce) where ad_nonce is not null;

create table if not exists public.kd_ad_tx (
  tx text primary key,
  created_at timestamptz not null default now(),
  user_id uuid references public.kd_users(id) on delete set null,
  unit text,
  granted int not null default 0
);
alter table public.kd_ad_tx enable row level security;
revoke all on public.kd_ad_tx from anon, authenticated;

-- video başladı: yeni tek kullanımlık kod
create or replace function public.kd_ad_start(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); u kd_users; n text := encode(extensions.gen_random_bytes(16), 'hex');
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select * into u from kd_users where id = me;
  if u.ad_day = kd_today() and u.ad_count >= 20 then raise exception 'Bugünlük video hakkın bitti. Yarın yine izleyebilirsin.'; end if;
  update kd_users set ad_started_at = now(), ad_nonce = n where id = me;
  return (kd_wallet_of(me)::jsonb || jsonb_build_object('ad_nonce', n))::json;
end $$;

-- Google'dan gelen doğrulanmış "video izlendi" haberi: +2 kalıcı jeton
create or replace function public.kd_ad_ssv(p_secret text, p_tx text, p_nonce text, p_unit text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare u kd_users; c int;
begin
  if not kd_judge_ok(p_secret) then raise exception 'Yetkisiz.'; end if;
  if coalesce(p_tx, '') = '' then return json_build_object('granted', 0); end if;
  insert into kd_ad_tx(tx, unit) values (p_tx, p_unit) on conflict (tx) do nothing;
  if not found then return json_build_object('granted', 0, 'dup', true); end if;
  select * into u from kd_users where ad_nonce = p_nonce and coalesce(p_nonce, '') <> '' for update;
  if u.id is null then return json_build_object('granted', 0); end if;
  c := case when u.ad_day = kd_today() then u.ad_count else 0 end;
  update kd_users set ad_nonce = null, ad_started_at = null where id = u.id;
  update kd_ad_tx set user_id = u.id where tx = p_tx;
  if c >= 20 then return json_build_object('granted', 0, 'limit', true); end if;
  update kd_users set ad_day = kd_today(), ad_count = c + 1, tok_bank = tok_bank + 2 where id = u.id;
  update kd_ad_tx set granted = 2 where tx = p_tx;
  insert into kd_token_log(user_id, delta, kind) values (u.id, 2, 'video');
  return json_build_object('granted', 2);
end $$;

-- eski "telefon söylerse jeton ver" yolu kapandı
create or replace function public.kd_ad_reward(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
begin
  raise exception 'Video jetonu artık reklam sunucusu doğrulayınca veriliyor.';
end $$;

revoke all on function public.kd_ad_reward(text) from public, anon, authenticated;
revoke all on function public.kd_ad_ssv(text, text, text, text) from public;
grant execute on function public.kd_ad_ssv(text, text, text, text) to anon, authenticated;
grant execute on function public.kd_ad_start(text) to anon, authenticated;

select 'reklam kurulumu tamam' as sonuc;
