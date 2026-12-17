-- =====================================================================
-- BÖLGE (Türkiye / İngiltere) — iki sürüm birbiriyle eşleşmez
-- Türk sürümündekiler Türklerle, İngilizce (Premier Lig) sürümündekiler kendi aralarında oynar
-- (Tek Kişilik, arkadaş daveti, ligler). Uygulama açılınca kd_set_region ile bölgesini bildirir.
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
