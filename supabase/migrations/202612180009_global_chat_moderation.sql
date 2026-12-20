-- Apply after 000008 as the same database owner. No accounts are enrolled here.
begin;

-- Ownership is managed out of band. No API (including the grant RPC) writes this table.
create table horizon_chat_private.owners (
    user_id uuid primary key references horizon_chat_private.profiles(user_id) on delete restrict
);
create table horizon_chat_private.chat_bans (
    id bigint generated always as identity unique,
    user_id uuid primary key references horizon_chat_private.profiles(user_id) on delete cascade,
    blocked_at timestamptz not null default pg_catalog.clock_timestamp()
);
create table horizon_chat_private.moderation_log (
    id bigint generated always as identity primary key,
    occurred_at timestamptz not null default pg_catalog.clock_timestamp(),
    actor_id uuid references auth.users(id) on delete set null,
    target_id uuid references auth.users(id) on delete set null,
    action text not null,
    message_id bigint,
    capability text
);
alter table horizon_chat_private.owners enable row level security;
alter table horizon_chat_private.chat_bans enable row level security;
alter table horizon_chat_private.moderation_log enable row level security;
revoke all on horizon_chat_private.owners, horizon_chat_private.chat_bans,
    horizon_chat_private.moderation_log from public, anon, authenticated, service_role;
revoke all on sequence horizon_chat_private.chat_bans_id_seq, horizon_chat_private.moderation_log_id_seq
    from public, anon, authenticated, service_role;
create index chat_hidden_by_moderation on horizon_chat_private.messages (id desc) where moderated_at is not null;

create function horizon_chat_private.capability_names() returns text[]
language sql immutable security invoker set search_path = '' as $$
    select array['stats','reports','review','hide_reported','hide','hidden','restore','block','blocked','unblock']
$$;

-- Exactly the old queue and review powers, including hiding only reported messages.
-- No existing grant implies ownership, direct hide, reading hidden posts or blocking.
alter table horizon_chat_private.admins add column capabilities text[] not null
    default array['stats','reports','review','hide_reported'],
    add constraint chat_grants_valid check (cardinality(capabilities) > 0
        and array_position(capabilities,null) is null
        and capabilities <@ horizon_chat_private.capability_names());

create function horizon_chat_private.is_owner(p_uid uuid) returns boolean
language sql stable security invoker set search_path = '' as $$
    select exists (select 1 from horizon_chat_private.owners where user_id = p_uid)
$$;

-- Serialize rare administrative writes, including grants, before rechecking access.
-- Normal feed reads and sends never need the global moderation lock.
create function horizon_chat_private.guard_owners() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    if tg_op = 'DELETE' then
        if not exists (select 1 from horizon_chat_private.owners where user_id <> old.user_id) then
            raise sqlstate 'PT409' using message = 'chat_last_owner';
        end if;
        return old;
    end if;
    if tg_op <> 'INSERT' or not exists (
        select 1 from auth.users u where u.id = new.user_id and u.email_confirmed_at is not null
    ) or exists (select 1 from horizon_chat_private.chat_bans where user_id = new.user_id) then
        raise sqlstate 'PT409' using message = 'chat_invalid_owner';
    end if;
    return new;
end;
$$;
create trigger chat_guard_owners before insert or delete or update on horizon_chat_private.owners
    for each row execute function horizon_chat_private.guard_owners();

create function horizon_chat_private.capabilities(p_uid uuid) returns text[]
language sql stable security invoker set search_path = '' as $$
    select case when horizon_chat_private.is_owner(p_uid) then horizon_chat_private.capability_names()
                else coalesce((select a.capabilities from horizon_chat_private.admins a where a.user_id=p_uid),
                              '{}'::text[]) end
$$;

create function horizon_chat_private.require_capabilities(p_required text[]) returns uuid
language plpgsql stable security invoker set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    if not coalesce(cardinality(p_required)>0 and p_required <@ horizon_chat_private.capabilities(v_uid),false) then
        raise sqlstate 'PT403' using message = 'chat_admin_required';
    end if;
    return v_uid;
end;
$$;

-- Reuse the public appearance projection introduced in 008. A guest receives
-- only a boolean alongside an already-visible author, never a ban or role list.
create or replace function horizon_chat_private.appearance(p_uid uuid, p_custom text) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
        'custom_avatar',p_custom,
        'is_admin',case when horizon_chat_private.is_owner(p_uid) or
            exists (select 1 from horizon_chat_private.admins a where a.user_id = p_uid) then true end,
        'chat_blocked',(select true from horizon_chat_private.chat_bans b where b.user_id = p_uid)))
$$;

create or replace function horizon_chat_private.get_profile() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    return (select pg_catalog.jsonb_build_object('user_id', p.user_id, 'nickname', p.nickname,
                'skin_face', p.skin_face, 'bio', p.bio, 'prefix', p.chat_prefix, 'avatar_mode',p.avatar_mode,
                'is_owner',horizon_chat_private.is_owner(v_uid),
                'capabilities',horizon_chat_private.capabilities(v_uid))
                || horizon_chat_private.appearance(p.user_id,p.custom_avatar)
            from horizon_chat_private.profiles p where p.user_id = v_uid);
end;
$$;

-- Keep 005's edit and cooldown rules. Return the canonical private profile
-- after edits so a blocked sender cannot temporarily lose the composer state.
create or replace function horizon_chat_private.set_nickname(p_nickname text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_nick text := pg_catalog.btrim(p_nickname);
    v_profile horizon_chat_private.profiles%rowtype;
begin
    if v_nick is null or char_length(v_nick) not between 3 and 24
       or (v_nick collate pg_catalog."C") !~ '^[A-Za-zА-Яа-яЁё0-9_][A-Za-zА-Яа-яЁё0-9_-]*$' then
        raise sqlstate 'PT400' using message = 'chat_invalid_nickname';
    end if;
    insert into horizon_chat_private.profiles (user_id, nickname)
    values (v_uid, v_nick)
    on conflict (user_id) do update set
        nickname = excluded.nickname,
        nickname_changed_at = pg_catalog.clock_timestamp()
    where profiles.nickname <> excluded.nickname
      and profiles.nickname_changed_at <= pg_catalog.clock_timestamp() - interval '24 hours';
    select p.* into strict v_profile from horizon_chat_private.profiles p where p.user_id = v_uid;
    if v_profile.nickname <> v_nick then
        raise sqlstate 'PT429' using message = 'chat_nickname_cooldown';
    end if;
    return horizon_chat_private.get_profile();
exception when unique_violation then
    raise sqlstate 'PT409' using message = 'chat_nickname_taken';
end;
$$;

create or replace function horizon_chat_private.set_bio(p_bio text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_bio text;
    v_profile horizon_chat_private.profiles%rowtype;
    v_now timestamptz;
begin
    if p_bio is not null then
        if octet_length(p_bio) > 1024 or p_bio ~ '[[:cntrl:]]'
           or p_bio ~ U&'[\061C\200E\200F\2028-\202E\2066-\2069]' then
            raise sqlstate 'PT400' using message = 'chat_invalid_bio';
        end if;
        v_bio := pg_catalog.btrim(p_bio, U&' \00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\202F\205F\3000');
        if char_length(v_bio) not between 1 and 160
           or pg_catalog.translate(v_bio, U&' \00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\200B\200C\200D\202F\205F\2060\3000\FEFF', '') = '' then
            raise sqlstate 'PT400' using message = 'chat_invalid_bio';
        end if;
    end if;
    select p.* into v_profile from horizon_chat_private.profiles p where p.user_id = v_uid for update;
    if not found then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
    v_now := pg_catalog.clock_timestamp();
    if v_bio is distinct from v_profile.bio then
        if v_bio is not null and v_profile.bio_changed_at > v_now - interval '30 seconds' then
            raise sqlstate 'PT429' using message = 'chat_bio_cooldown';
        end if;
        update horizon_chat_private.profiles
        set bio = v_bio, bio_changed_at = v_now where user_id = v_uid
        returning * into v_profile;
    end if;
    return horizon_chat_private.get_profile();
end;
$$;

-- Sanitize on the server, including for old clients. No hidden text in either
-- personal restoration list, the public feed, card lookup or the author's feed.
create or replace function horizon_chat_private.list_messages(p_before_id bigint, p_limit integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_limit integer := coalesce(p_limit, 40);
begin
    perform horizon_chat_private.require_profile(v_uid);
    if v_limit not between 1 and 100 or (p_before_id is not null and p_before_id < 1) then
        raise sqlstate 'PT400' using message = 'chat_invalid_pagination';
    end if;
    return (
        select coalesce(pg_catalog.jsonb_agg(
            horizon_chat_private.message_json(q.id, q.author_id, q.nickname, q.body, q.created_at)
            || pg_catalog.jsonb_build_object('prefix',q.chat_prefix,'skin_face',q.skin_face,
                                             'moderation_hidden',q.hidden)
            || horizon_chat_private.appearance(q.author_id,q.custom_avatar)
            order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, m.author_id, p.nickname, p.chat_prefix, p.skin_face, p.custom_avatar, m.created_at,
                   m.moderated_at is not null as hidden,
                   case when m.moderated_at is null then m.body else 'Это сообщение скрыто модерацией' end as body
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where (p_before_id is null or m.id < p_before_id)
              and ((m.moderated_at is not null and m.author_id = v_uid) or
                   (m.moderated_at is null
                    and not exists (select 1 from horizon_chat_private.blocks b
                                    where b.owner_id = v_uid and b.blocked_id = m.author_id)
                    and not exists (select 1 from horizon_chat_private.hidden_messages h
                                    where h.viewer_id = v_uid and h.message_id = m.id)))
            order by m.id desc limit v_limit
        ) q
    );
end;
$$;

-- A single snapshot for the open member feed and the composer's own status.
-- Includes an empty room, a private-only author and a user with no visible posts.
create function horizon_chat_private.member_feed() returns jsonb
language sql stable security definer set search_path = '' as $$
    select pg_catalog.jsonb_build_object('profile',horizon_chat_private.get_profile(),
                                        'messages',horizon_chat_private.list_messages(null,40))
$$;

-- Both existing sends call send_message(), which already locks this profile.
-- Also guard the insert itself. The same row lock serializes bans with sends.
create function horizon_chat_private.guard_post() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if tg_op = 'UPDATE' then
        if new.author_id is distinct from old.author_id or new.id is distinct from old.id then
            raise sqlstate 'PT409' using message = 'chat_immutable_author';
        end if;
        return new;
    end if;
    perform 1 from horizon_chat_private.profiles where user_id = new.author_id for update;
    if exists (select 1 from horizon_chat_private.chat_bans where user_id = new.author_id) then
        raise sqlstate 'PT403' using message = 'chat_blocked';
    end if;
    return new;
end;
$$;
create trigger chat_guard_post before insert or update of author_id,id on horizon_chat_private.messages
    for each row execute function horizon_chat_private.guard_post();

-- Check before the rate limiter, so an immediately blocked sender gets a
-- specific denial. Keep 004's content/rate checks and 006's publication opt-in.
create or replace function horizon_chat_private.send_message(p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_body text := pg_catalog.btrim(p_body);
    v_at timestamptz;
    v_profile horizon_chat_private.profiles%rowtype;
    v_id bigint;
begin
    if v_body is null or char_length(v_body) not between 1 and 500
       or octet_length(v_body) > 2000 or v_body ~ '[[:cntrl:]]'
       or v_body ~ U&'[\202A-\202E\2066-\2069]'
       or pg_catalog.translate(v_body, U&' \00A0\200B\200C\200D\2060\FEFF', '') = '' then
        raise sqlstate 'PT400' using message = 'chat_invalid_message';
    end if;
    -- Serialize concurrent sends for one user. Recheck server clock after taking the lock.
    select p.* into v_profile from horizon_chat_private.profiles p
    where p.user_id = v_uid for update;
    if not found then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
    if exists (select 1 from horizon_chat_private.chat_bans where user_id = v_uid) then
        raise sqlstate 'PT403' using message = 'chat_blocked';
    end if;
    v_at := pg_catalog.clock_timestamp();
    if v_profile.last_sent_at > v_at - interval '2 seconds'
       or (select count(*) from horizon_chat_private.messages m
           where m.author_id = v_uid and m.created_at > v_at - interval '1 minute') >= 20 then
        raise sqlstate 'PT429' using message = 'chat_send_rate_limited';
    end if;
    insert into horizon_chat_private.messages (author_id, body, created_at)
    values (v_uid, v_body, v_at) returning id into v_id;
    update horizon_chat_private.profiles set last_sent_at = v_at where user_id = v_uid;
    return horizon_chat_private.message_json(v_id, v_uid, v_profile.nickname, v_body, v_at)
        || pg_catalog.jsonb_build_object('prefix', v_profile.chat_prefix, 'skin_face', v_profile.skin_face)
        || horizon_chat_private.appearance(v_uid,v_profile.custom_avatar);
end;
$$;

-- No guest signal for a private-only user or someone outside the public window.
create function horizon_chat_private.signal_ban() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := case when tg_op = 'DELETE' then old.user_id else new.user_id end;
begin
    if exists (
        select 1 from (
            select m.author_id from horizon_chat_private.messages m
            where m.guest_visible and m.moderated_at is null
              and m.created_at >= (select c.enabled_at from horizon_chat_private.public_cutover c where c.singleton)
            order by m.id desc limit 40
        ) recent where recent.author_id = v_uid
    ) then
        update public.horizon_chat_feed_revision set revision = revision + 1 where id = 1;
    end if;
    return null;
end;
$$;
create trigger chat_signal_ban after insert or delete on horizon_chat_private.chat_bans
    for each row execute function horizon_chat_private.signal_ban();

-- 008's combined queue is still callable, but only with both read permissions.
create or replace function horizon_chat_private.require_admin() returns uuid
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.require_capabilities(array['stats','reports'])
$$;

create function horizon_chat_private.admin_page(p_section text, p_before_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid;
begin
    if p_section is null or p_section not in ('stats','reports','hidden','blocked') then
        raise sqlstate 'PT400' using message = 'chat_invalid_section';
    end if;
    v_uid := horizon_chat_private.require_capabilities(array[p_section]);
    if p_section = 'stats' then
        return pg_catalog.jsonb_build_object(
            'players',(select count(*) from horizon_chat_private.profiles),
            'visible',(select count(*) from horizon_chat_private.messages where moderated_at is null),
            'hidden',(select count(*) from horizon_chat_private.messages where moderated_at is not null),
            'blocked',(select count(*) from horizon_chat_private.chat_bans),
            'open_reports',(select count(*) from horizon_chat_private.reports r
                join horizon_chat_private.messages m on m.id = r.message_id
                where r.reviewed_at is null and m.moderated_at is null));
    elsif p_section = 'reports' then
        return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb) from (
            select m.id,p.nickname,m.body,m.created_at,count(*) as total,min(r.reason) as reason,
                exists (select 1 from horizon_chat_private.chat_bans b where b.user_id=m.author_id) as chat_blocked,
                m.author_id=v_uid as mine
            from horizon_chat_private.reports r
            join horizon_chat_private.messages m on m.id=r.message_id
            join horizon_chat_private.profiles p on p.user_id=m.author_id
            where r.reviewed_at is null and m.moderated_at is null
              and (p_before_id is null or m.id<p_before_id)
            group by m.id,p.nickname order by m.id desc limit 40
        ) q);
    elsif p_section = 'hidden' then
        return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb) from (
            select m.id,p.nickname,m.body,m.created_at,m.moderated_at,
                   (m.guest_visible and m.created_at >=
                       (select enabled_at from horizon_chat_private.public_cutover where singleton)) as guest_visible
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id=m.author_id
            where m.moderated_at is not null and m.author_id<>v_uid
              and (p_before_id is null or m.id<p_before_id)
            order by m.id desc limit 40
        ) q);
    else
        return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb) from (
            select b.id,p.nickname,b.blocked_at as created_at
            from horizon_chat_private.chat_bans b join horizon_chat_private.profiles p on p.user_id=b.user_id
            where b.user_id<>v_uid and (p_before_id is null or b.id<p_before_id)
            order by b.id desc limit 40
        ) q);
    end if;
end;
$$;

-- An action never accepts a nickname, target account, moderator identity or role
-- from the client. A ban ID identifies a particular ban, even after a re-ban.
create function horizon_chat_private.admin_action(p_action text, p_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid;
    v_target uuid;
    v_hidden boolean;
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    if p_action is null or p_action not in ('hide','restore','block','unblock') then
        raise sqlstate 'PT400' using message = 'chat_invalid_action';
    end if;
    v_uid := horizon_chat_private.require_capabilities(case p_action
        when 'restore' then array['hidden','restore']
        when 'unblock' then array['blocked','unblock']
        else array[p_action] end);
    if p_action='unblock' then
        select b.user_id into v_target from horizon_chat_private.chat_bans b where b.id=p_id;
    else
        select m.author_id,m.moderated_at is not null into v_target,v_hidden
        from horizon_chat_private.messages m where m.id=p_id for update;
        if v_hidden is distinct from (p_action='restore') then return false; end if;
    end if;
    if v_target is null then return false; end if;
    if v_target = v_uid or horizon_chat_private.is_owner(v_target)
       or (p_action in ('block','unblock') and not horizon_chat_private.is_owner(v_uid)
           and exists (select 1 from horizon_chat_private.admins where user_id=v_target)) then
        raise sqlstate 'PT409' using message = 'chat_protected_target';
    end if;

    if p_action in ('block','unblock') then
        perform 1 from horizon_chat_private.profiles where user_id=v_target for update;
        if not found then return false; end if;
        if p_action='block' then
            insert into horizon_chat_private.chat_bans(user_id) values(v_target) on conflict do nothing;
        else
            delete from horizon_chat_private.chat_bans where id=p_id and user_id=v_target;
        end if;
        if not found then return false; end if;
    else
        -- A direct hide does not grant the power to close reports. Pending reports
        -- are excluded while hidden and return on restoration if left unresolved.
        update horizon_chat_private.messages
            set moderated_at=case when p_action='hide' then pg_catalog.clock_timestamp() end
            where id=p_id;
    end if;
    insert into horizon_chat_private.moderation_log(actor_id,target_id,action,message_id)
        values(v_uid,v_target,p_action,case when p_action<>'unblock' then p_id end);
    return true;
end;
$$;

create or replace function horizon_chat_private.admin_review(p_message_id bigint, p_hide boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid;
    v_target uuid;
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    v_uid := horizon_chat_private.require_capabilities(array['reports','review']);
    if p_hide is null then raise sqlstate 'PT400' using message = 'chat_invalid_review'; end if;
    if p_hide and not (horizon_chat_private.capabilities(v_uid) && array['hide_reported','hide']) then
        raise sqlstate 'PT403' using message = 'chat_admin_required';
    end if;
    select m.author_id into v_target from horizon_chat_private.messages m
        where m.id = p_message_id and m.moderated_at is null for update;
    if not found then return false; end if;
    if v_target=v_uid or (p_hide and horizon_chat_private.is_owner(v_target)) then
        raise sqlstate 'PT409' using message = 'chat_protected_target';
    end if;
    update horizon_chat_private.reports set reviewed_at = pg_catalog.clock_timestamp(), reviewed_by = v_uid
        where message_id = p_message_id and reviewed_at is null;
    if not found then return false; end if;
    if p_hide then
        update horizon_chat_private.messages set moderated_at = pg_catalog.clock_timestamp()
        where id = p_message_id;
    end if;
    insert into horizon_chat_private.moderation_log(actor_id,target_id,action,message_id)
        values(v_uid,v_target,case when p_hide then 'review_hide' else 'review' end,p_message_id);
    return true;
end;
$$;

-- Only the owner sees the directory. Return the immutable ID to bind each
-- capability switch to the exact account the owner selected.
create function horizon_chat_private.admin_people(p_query text, p_before_id uuid, p_staff_only boolean)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    if not horizon_chat_private.is_owner(v_uid) then
        raise sqlstate 'PT403' using message = 'chat_owner_required';
    end if;
    if p_query is null or char_length(p_query)>24 or p_staff_only is null then
        raise sqlstate 'PT400' using message = 'chat_invalid_search';
    end if;
    return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb)
        from (select p.user_id as id,p.nickname,coalesce(a.capabilities,'{}'::text[]) as capabilities
              from horizon_chat_private.profiles p
              join auth.users u on u.id=p.user_id
              left join horizon_chat_private.admins a on a.user_id=p.user_id
              where not horizon_chat_private.is_owner(p.user_id)
                and (u.email_confirmed_at is not null or a.user_id is not null)
                and (not p_staff_only or a.user_id is not null)
                and (p_before_id is null or p.user_id<p_before_id)
                and pg_catalog.strpos(pg_catalog.lower(p.nickname),pg_catalog.lower(p_query))>0
              order by p.user_id desc limit 40) q);
end;
$$;

create function horizon_chat_private.admin_capability(p_user_id uuid, p_capability text, p_enabled boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid;
    v_current text[];
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    v_uid := horizon_chat_private.require_actor();
    if not horizon_chat_private.is_owner(v_uid) then
        raise sqlstate 'PT403' using message = 'chat_owner_required';
    end if;
    if p_capability is null or not p_capability=any(horizon_chat_private.capability_names())
       or p_enabled is null or p_user_id is null then
        raise sqlstate 'PT400' using message = 'chat_invalid_capability';
    end if;
    if p_user_id=v_uid or horizon_chat_private.is_owner(p_user_id) then
        raise sqlstate 'PT409' using message = 'chat_protected_target';
    end if;
    perform 1 from horizon_chat_private.profiles p join auth.users u on u.id=p.user_id
        where p.user_id=p_user_id and (not p_enabled or u.email_confirmed_at is not null) for update of p;
    if not found then return false; end if;
    v_current := horizon_chat_private.capabilities(p_user_id);
    if p_enabled = (p_capability=any(v_current)) then return false; end if;
    if p_enabled then
        insert into horizon_chat_private.admins(user_id,capabilities) values(p_user_id,v_current||p_capability)
            on conflict (user_id) do update set capabilities=excluded.capabilities;
    elsif cardinality(v_current)=1 then
        delete from horizon_chat_private.admins where user_id=p_user_id;
    else
        update horizon_chat_private.admins set capabilities=pg_catalog.array_remove(v_current,p_capability)
            where user_id=p_user_id;
    end if;
    insert into horizon_chat_private.moderation_log(actor_id,target_id,action,capability)
        values(v_uid,p_user_id,case when p_enabled then 'grant' else 'revoke' end,p_capability);
    return true;
end;
$$;

revoke all on function horizon_chat_private.capability_names(), horizon_chat_private.is_owner(uuid),
    horizon_chat_private.guard_owners(), horizon_chat_private.capabilities(uuid),
    horizon_chat_private.require_capabilities(text[]), horizon_chat_private.guard_post(),
    horizon_chat_private.signal_ban() from public, anon, authenticated, service_role;

create function public.chat_member_feed()
returns jsonb language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.member_feed()
$$;
revoke all on function horizon_chat_private.member_feed(), public.chat_member_feed()
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.member_feed(), public.chat_member_feed()
    to authenticated;

create function public.chat_admin_page(p_section text, p_before_id bigint default null)
returns jsonb language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.admin_page(p_section,p_before_id)
$$;
revoke all on function horizon_chat_private.admin_page(text,bigint), public.chat_admin_page(text,bigint)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.admin_page(text,bigint), public.chat_admin_page(text,bigint)
    to authenticated;

create function public.chat_admin_action(p_action text, p_id bigint)
returns boolean language sql security invoker set search_path = '' as $$
    select horizon_chat_private.admin_action(p_action,p_id)
$$;
revoke all on function horizon_chat_private.admin_action(text,bigint), public.chat_admin_action(text,bigint)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.admin_action(text,bigint), public.chat_admin_action(text,bigint)
    to authenticated;

create function public.chat_admin_people(p_query text, p_before_id uuid default null, p_staff_only boolean default false)
returns jsonb language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.admin_people(p_query,p_before_id,p_staff_only)
$$;
revoke all on function horizon_chat_private.admin_people(text,uuid,boolean), public.chat_admin_people(text,uuid,boolean)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.admin_people(text,uuid,boolean), public.chat_admin_people(text,uuid,boolean)
    to authenticated;

create function public.chat_admin_capability(p_user_id uuid, p_capability text, p_enabled boolean)
returns boolean language sql security invoker set search_path = '' as $$
    select horizon_chat_private.admin_capability(p_user_id,p_capability,p_enabled)
$$;
revoke all on function horizon_chat_private.admin_capability(uuid,text,boolean), public.chat_admin_capability(uuid,text,boolean)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.admin_capability(uuid,text,boolean), public.chat_admin_capability(uuid,text,boolean)
    to authenticated;

notify pgrst, 'reload schema';
commit;
