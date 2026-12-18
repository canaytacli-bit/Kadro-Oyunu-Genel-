-- =====================================================================
-- KÜFÜR FİLTRESİ + ŞİKÂYET ET / ENGELLE + JOKER ÜCRETİ SUNUCUDA (Supabase > SQL Editor'de bir kez çalıştır)
-- Birden fazla çalıştırmak zarar vermez. Eski oyun sürümüyle de çalışır (canlıyı bozmaz).
-- 1) kd_badwords: yasak kelime listesi. Table Editor'den kelime ekleyip silebilirsin.
--    tam = false: kelimenin içinde geçerse yasak (ör. "siktir"). tam = true: yalnızca tek başına kelime olarak yasak (ör. "amk").
--    Kelimeleri küçük harfle yaz; ş, ç, ğ, ö, ü yerine s, c, g, o, u yaz. "ı" harfi ayrı sayılır (gerekirse iki yazımı da ekle).
-- 2) Kullanıcı adı, lig adı ve davetteki soru metni bu listeye göre denetlenir.
-- 3) kd_blocks: engellenen oyuncular. Engellenen oyuncu arkadaş isteği / maç daveti / lig daveti gönderemez,
--    Tek Kişilik'te iki taraf eşleşmez.
-- 4) kd_reports: şikâyetler. Okumak için Table Editor > kd_reports_oku (en yeni üstte).
-- 5) kd_joker: joker ücretini artık sunucu sayar (aynı kadroda 1., 2., 3. joker = 1, 2, 3 token).
-- =====================================================================

-- ---- 1) yasak kelimeler
create table if not exists public.kd_badwords (w text primary key, tam boolean not null default false);
alter table public.kd_badwords enable row level security;
revoke all on public.kd_badwords from anon, authenticated;
insert into public.kd_badwords(w, tam) values
  ('orospu', false),
  ('orosbu', false),
  ('orspu', false),
  ('kahpe', false),
  ('yarrak', false),
  ('dalyarak', false),
  ('amcik', false),
  ('aminakoy', false),
  ('aminako', false),
  ('sikerim', false),
  ('siktir', false),
  ('sikeyim', false),
  ('sikik', false),
  ('sikis', false),
  ('siktim', false),
  ('siktig', false),
  ('sikiyim', false),
  ('sokarim', false),
  ('sokayim', false),
  ('pezevenk', false),
  ('pezeveng', false),
  ('yavsak', false),
  ('surtuk', false),
  ('kancik', false),
  ('gotveren', false),
  ('gotune', false),
  ('gotunu', false),
  ('serefsiz', false),
  ('yarragi', false),
  ('fuck', false),
  ('nigger', false),
  ('nigga', false),
  ('faggot', false),
  ('whore', false),
  ('asshole', false),
  ('wanker', false),
  ('dickhead', false),
  ('pussy', false),
  ('vagina', false),
  ('porno', false),
  ('rapist', false),
  ('retard', false),
  ('hitler', false),
  ('amcık', false),
  ('amınakoy', false),
  ('amınako', false),
  ('kancık', false),
  ('amk', true),
  ('aq', true),
  ('amq', true),
  ('pic', true),
  ('got', true),
  ('bok', true),
  ('pust', true),
  ('yarak', true),
  ('tasak', true),
  ('fuk', true),
  ('nazi', true),
  ('pkk', true),
  ('isid', true),
  ('isis', true),
  ('cum', true),
  ('sex', true),
  ('seks', true),
  ('slut', true),
  ('sik', true),
  ('sikim', true),
  ('shit', true),
  ('twat', true),
  ('bitch', true),
  ('penis', true),
  ('ibne', true),
  ('cunt', true),
  ('gavat', true),
  ('bastard', true),
  ('porn', true)
on conflict (w) do nothing;

-- metni sadeleştir: küçük harf, aksanlı harfler düz harfe. "ı" ayrı tutulur: "sık", "şık" gibi masum kelimeler yasak sayılmasın.
create or replace function public.kd_text_norm(s text) returns text
language sql immutable set search_path = public, extensions as $$
  select translate(lower(replace(coalesce(s, ''), 'İ', 'i')),
    'çğöşüâîûéèêëáàäãåíìïóòôõøúùñšćčžłýÿ', 'cgosuaiueeeeaaaaaiiiooooouunscczlyy')
$$;

-- yasak kelime var mı? (s1kt1r, fuuuck, amk34 gibi yazımlar da yakalanır)
create or replace function public.kd_bad_text(s text) returns boolean
language plpgsql stable security definer set search_path = public, extensions as $$
declare n text := kd_text_norm(s); toks text[]; lt text[]; lt0 text[];
begin
  if btrim(n) = '' then return false; end if;
  select coalesce(array_agg(t), '{}') into toks from regexp_split_to_table(n, '[^a-zı]+') t where t <> '';
  select coalesce(array_agg(x), '{}') into lt from (
    select regexp_replace(translate(t, '0134578@$!', 'oieastbasi'), '[^a-zı]', '', 'g') x
    from regexp_split_to_table(n, '[^a-zı0-9@$!]+') t where t <> '') q where x <> '';
  lt0 := lt;
  lt := lt || array(select regexp_replace(x, '(.)\1+', '\1', 'g') from unnest(lt) x);
  return exists (select 1 from kd_badwords b, unnest(lt) x where not b.tam and position(b.w in x) > 0)
      or exists (select 1 from kd_badwords b where b.tam and (b.w = any(toks) or b.w = any(lt0)));
end $$;
revoke all on function public.kd_text_norm(text), public.kd_bad_text(text) from public, anon, authenticated;

-- ---- 2) denetim noktaları
create or replace function public.kd_guard_username() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.username not like 'silinmis\_%' and (kd_bad_text(new.username)
     or kd_text_norm(new.username) ~ '(admin|moderator|yonetici|kadroduellosu|kadro_duellosu|destek|support|official|resmi|sistem|system)') then
    raise exception 'Bu kullanıcı adı uygun değil. Lütfen başka bir ad seç.';
  end if;
  return new;
end $$;
drop trigger if exists kd_guard_username on public.kd_users;
create trigger kd_guard_username before insert or update of username on public.kd_users
  for each row execute function public.kd_guard_username();

create or replace function public.kd_guard_league_name() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if kd_bad_text(new.name) then raise exception 'Bu lig adı uygun değil. Lütfen başka bir ad seç.'; end if;
  return new;
end $$;
drop trigger if exists kd_guard_league_name on public.kd_leagues;
create trigger kd_guard_league_name before insert or update of name on public.kd_leagues
  for each row execute function public.kd_guard_league_name();

-- ---- 3) engelleme
create table if not exists public.kd_blocks (
  user_id uuid not null references public.kd_users(id) on delete cascade,     -- engelleyen
  blocked_id uuid not null references public.kd_users(id) on delete cascade,  -- engellenen
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_id)
);
alter table public.kd_blocks enable row level security;
revoke all on public.kd_blocks from anon, authenticated;

create or replace function public.kd_is_blocked(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public, extensions as $$
  select a is not null and b is not null and exists (select 1 from kd_blocks
    where (user_id = a and blocked_id = b) or (user_id = b and blocked_id = a))
$$;

-- davette yazılan soru + engel kontrolü (yeni maç ve Tek Kişilik eşleşmesi)
create or replace function public.kd_guard_match() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if tg_op = 'INSERT' and kd_bad_text(new.kisit) then
    raise exception 'Soruda uygun olmayan bir kelime var. Lütfen soruyu değiştir.';
  end if;
  if new.invitee is not null and (tg_op = 'INSERT' or old.invitee is distinct from new.invitee)
     and kd_is_blocked(new.inviter, new.invitee) then
    raise exception 'Bu oyuncuyla maç yapamazsın (engellendi).';
  end if;
  return new;
end $$;
drop trigger if exists kd_guard_match on public.kd_matches;
create trigger kd_guard_match before insert or update of invitee on public.kd_matches
  for each row execute function public.kd_guard_match();

create or replace function public.kd_guard_friend() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if kd_is_blocked(new.user_id, new.friend_id) then raise exception 'Bu oyuncuyu arkadaş olarak ekleyemezsin (engellendi).'; end if;
  return new;
end $$;
drop trigger if exists kd_guard_friend on public.kd_friends;
create trigger kd_guard_friend before insert on public.kd_friends
  for each row execute function public.kd_guard_friend();

create or replace function public.kd_guard_league_member() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
declare o uuid; nm text;
begin
  select owner into o from kd_leagues where id = new.league_id;
  if o <> new.user_id and kd_is_blocked(o, new.user_id) then
    select username into nm from kd_users where id = new.user_id;
    raise exception '% bu lige eklenemez (engellendi).', nm;
  end if;
  return new;
end $$;
drop trigger if exists kd_guard_league_member on public.kd_league_members;
create trigger kd_guard_league_member before insert on public.kd_league_members
  for each row execute function public.kd_guard_league_member();

revoke all on function public.kd_is_blocked(uuid, uuid), public.kd_guard_username(), public.kd_guard_league_name(),
  public.kd_guard_match(), public.kd_guard_friend(), public.kd_guard_league_member() from public, anon, authenticated;

-- engellediklerim listesi
create or replace function public.kd_blocks_list(p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  return coalesce((select json_agg(x order by lower(x.username)) from (
    select u.username, u.color, u.kit from kd_blocks b join kd_users u on u.id = b.blocked_id where b.user_id = me) x), '[]'::json);
end $$;

create or replace function public.kd_block(p_token text, p_username text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); them uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into them from kd_users where lower(username) = lower(btrim(coalesce(p_username, '')));
  if them is null then raise exception 'Bu kullanıcı adıyla bir üye yok.'; end if;
  if them = me then raise exception 'Kendini engelleyemezsin.'; end if;
  if (select count(*) from kd_blocks where user_id = me) >= 500 then raise exception 'Engelleme listen dolu.'; end if;
  insert into kd_blocks(user_id, blocked_id) values (me, them) on conflict do nothing;
  delete from kd_friends where (user_id = me and friend_id = them) or (user_id = them and friend_id = me);
  -- ondan gelen, henüz açılmamış davetler reddedilir
  update kd_matches set status = 'declined' where status = 'pending' and league_id is null
    and inviter = them and invitee = me and invitee_opened_at is null and invitee_team is null;
  return kd_blocks_list(p_token);
end $$;

create or replace function public.kd_unblock(p_token text, p_username text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token);
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  delete from kd_blocks where user_id = me and blocked_id = (select id from kd_users where lower(username) = lower(btrim(coalesce(p_username, ''))));
  return kd_blocks_list(p_token);
end $$;

-- ---- 4) şikâyet
create table if not exists public.kd_reports (
  id bigserial primary key,
  created_at timestamptz not null default now(),
  reporter uuid references public.kd_users(id) on delete set null,
  reported uuid references public.kd_users(id) on delete set null,
  reason text not null,      -- ad | lig | soru | hile | diger
  note text,
  status text not null default 'yeni'   -- yeni | bakildi
);
create index if not exists kd_reports_time on public.kd_reports (created_at desc);
alter table public.kd_reports enable row level security;
revoke all on public.kd_reports from anon, authenticated;

create or replace view public.kd_reports_oku as
  select r.id, r.created_at at time zone 'Europe/Istanbul' as zaman, a.username as sikayet_eden, b.username as sikayet_edilen,
    case r.reason when 'ad' then 'Uygunsuz kullanıcı adı' when 'lig' then 'Uygunsuz lig adı' when 'soru' then 'Uygunsuz soru'
      when 'hile' then 'Hile' else 'Diğer' end as sebep, r.note as aciklama, r.status as durum
  from kd_reports r left join kd_users a on a.id = r.reporter left join kd_users b on b.id = r.reported
  order by r.created_at desc;
revoke all on public.kd_reports_oku from anon, authenticated;

create or replace function public.kd_report(p_token text, p_username text, p_reason text, p_note text default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); them uuid;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  select id into them from kd_users where lower(username) = lower(btrim(coalesce(p_username, '')));
  if them is null then raise exception 'Bu kullanıcı adıyla bir üye yok.'; end if;
  if them = me then raise exception 'Kendini şikâyet edemezsin.'; end if;
  if coalesce(p_reason, '') not in ('ad', 'lig', 'soru', 'hile', 'diger') then raise exception 'Şikâyet sebebi seç.'; end if;
  if (select count(*) from kd_reports where reporter = me and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Bugün çok fazla şikâyet gönderdin. Yarın tekrar dene.';
  end if;
  if exists (select 1 from kd_reports where reporter = me and reported = them and reason = p_reason and created_at > now() - interval '1 day') then
    return json_build_object('ok', true);   -- aynı şikâyet zaten alındı
  end if;
  insert into kd_reports(reporter, reported, reason, note) values (me, them, p_reason, left(nullif(btrim(coalesce(p_note, '')), ''), 500));
  return json_build_object('ok', true);
end $$;

revoke all on function public.kd_blocks_list(text), public.kd_block(text, text), public.kd_unblock(text, text),
  public.kd_report(text, text, text, text) from public;
grant execute on function public.kd_blocks_list(text), public.kd_block(text, text), public.kd_unblock(text, text),
  public.kd_report(text, text, text, text) to anon, authenticated;

-- Tek Kişilik eşleşmesi: engellenen oyuncular birbirine eşlenmez (bolge-kurulum.sql'deki sürüm + 1 satır)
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
    and not kd_is_blocked(me, k.inviter)   -- engellenen oyuncularla eşleşme yok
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

-- ---- 5) joker ücreti sunucuda: aynı kadroda kaçıncı joker olduğunu sunucu sayar, telefonun söylediğinden az alınmaz.
-- p_match: kadro bir maça aitse (davet açıldıysa) maçın numarası. Yeni kadroda boş gelir: o zaman son maç
-- kurulduğundan (en fazla 2 saat) beri kullanılan jokerler sayılır.
drop function if exists public.kd_joker(text, int);
create or replace function public.kd_joker(p_token text, p_cost int, p_match uuid default null) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := kd_uid(p_token); k text := 'yeni'; used int; c int; since timestamptz;
begin
  if me is null then raise exception 'Oturum bitti, tekrar giriş yap.'; end if;
  if p_match is not null and exists (select 1 from kd_matches where id = p_match and status = 'pending' and (inviter = me or invitee = me)) then
    k := 'mac:' || p_match::text;
    select count(*) into used from kd_token_log where user_id = me and kind = 'joker' and note = k;
  else
    since := greatest(now() - interval '2 hours', coalesce((select max(created_at) from kd_matches where inviter = me), now() - interval '2 hours'));
    select count(*) into used from kd_token_log where user_id = me and kind = 'joker' and note = 'yeni' and created_at > since;
  end if;
  if used >= 11 then raise exception 'Bu kadroda daha fazla joker kullanılamaz.'; end if;
  c := greatest(coalesce(p_cost, 1), used + 1);
  if c > 11 then raise exception 'Joker ücreti hatalı.'; end if;
  perform kd_spend(me, c, 'joker', k);
  return (kd_wallet_of(me)::jsonb || jsonb_build_object('joker_cost', c, 'joker_n', used + 1))::json;
end $$;
revoke all on function public.kd_joker(text, int, uuid) from public;
grant execute on function public.kd_joker(text, int, uuid) to anon, authenticated;

notify pgrst, 'reload schema';
