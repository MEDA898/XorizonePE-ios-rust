-- Private social data; intentionally absent from global feed, admin queues and Realtime publication.
begin;

alter table horizon_chat_private.profiles add column dm_policy text not null default 'all'
    check (dm_policy in ('all','friends','nobody'));

create table horizon_chat_private.social_friends (
    lo uuid references horizon_chat_private.profiles(user_id) on delete cascade,
    hi uuid references horizon_chat_private.profiles(user_id) on delete cascade,
    sender uuid not null check (sender in (lo,hi)),
    accepted boolean not null default false,
    created_at timestamptz not null default pg_catalog.clock_timestamp(),
    check (lo<hi), primary key (lo,hi)
);
create index social_friends_hi on horizon_chat_private.social_friends(hi,created_at desc);
create index social_friends_lo on horizon_chat_private.social_friends(lo,created_at desc);

create table horizon_chat_private.social_threads (
    lo uuid references horizon_chat_private.profiles(user_id) on delete cascade,
    hi uuid references horizon_chat_private.profiles(user_id) on delete cascade,
    touched_at timestamptz not null default pg_catalog.clock_timestamp(),
    check (lo<hi), primary key (lo,hi)
);
create index social_threads_hi on horizon_chat_private.social_threads(hi,touched_at desc);
create index social_threads_lo on horizon_chat_private.social_threads(lo,touched_at desc);

create table horizon_chat_private.social_messages (
    id bigint generated always as identity primary key,
    lo uuid not null, hi uuid not null,
    sender uuid not null check (sender in (lo,hi)),
    body text not null check (pg_catalog.char_length(body) between 1 and 1500 and pg_catalog.octet_length(body)<=6000),
    created_at timestamptz not null default pg_catalog.clock_timestamp(),
    foreign key (lo,hi) references horizon_chat_private.social_threads on delete cascade
);
create index social_messages_thread on horizon_chat_private.social_messages(lo,hi,id desc);
create index social_messages_sender_time on horizon_chat_private.social_messages(sender,created_at desc);

create table horizon_chat_private.social_invites (
    id bigint generated always as identity primary key,
    sender uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    recipient uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    kind text not null check (kind in ('world','server')),
    target_ref text not null check ((target_ref collate pg_catalog."C") ~ '^[A-Za-z0-9_~-]{16,128}$'),
    state text not null default 'pending' check (state in ('pending','accepted','declined','wrong_host')),
    created_at timestamptz not null default pg_catalog.clock_timestamp(),
    expires_at timestamptz not null,
    answered_at timestamptz,
    check (sender<>recipient)
);
create index social_invites_sender on horizon_chat_private.social_invites(sender,created_at desc);
create index social_invites_recipient on horizon_chat_private.social_invites(recipient,created_at desc);

alter table horizon_chat_private.social_friends enable row level security;
alter table horizon_chat_private.social_threads enable row level security;
alter table horizon_chat_private.social_messages enable row level security;
alter table horizon_chat_private.social_invites enable row level security;
revoke all on table horizon_chat_private.social_friends,horizon_chat_private.social_threads,
    horizon_chat_private.social_messages,horizon_chat_private.social_invites
    from public,anon,authenticated,service_role;
revoke all on sequence horizon_chat_private.social_messages_id_seq,horizon_chat_private.social_invites_id_seq
    from public,anon,authenticated,service_role;

create function horizon_chat_private.social_available(p_actor uuid,p_peer uuid) returns boolean
language sql stable security invoker set search_path = '' as $$
 select p_actor<>p_peer
   and exists (select 1 from horizon_chat_private.profiles p where p.user_id=p_peer)
   and exists (select 1 from auth.users u where u.id=p_peer and u.email_confirmed_at is not null)
   and not exists (select 1 from horizon_chat_private.chat_bans b where b.user_id in (p_actor,p_peer))
   and not exists (select 1 from horizon_chat_private.blocks b
       where (b.owner_id=p_actor and b.blocked_id=p_peer) or (b.owner_id=p_peer and b.blocked_id=p_actor))
$$;
revoke all on function horizon_chat_private.social_available(uuid,uuid) from public,anon,authenticated,service_role;

-- All callers act only on their own authenticated account. No view takes a caller-supplied actor.
create function public.chat_social(p_action text,p_peer uuid default null,p_text text default null,
                                  p_id bigint default null,p_answer text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_now timestamptz := pg_catalog.clock_timestamp();
    v_lo uuid;
    v_hi uuid;
    v_prefs text;
    v_invite horizon_chat_private.social_invites%rowtype;
    v_message horizon_chat_private.social_messages%rowtype;
begin
    select p.dm_policy into v_prefs from horizon_chat_private.profiles p where p.user_id=v_uid;
    if not found or exists (select 1 from horizon_chat_private.chat_bans b where b.user_id=v_uid) then
        raise sqlstate 'PT403' using message='chat_social_unavailable';
    end if;
    if p_action='snapshot' then
        return pg_catalog.jsonb_build_object(
            'policy',v_prefs,
            'people',coalesce((
                select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(q) order by q.recent desc)
                from (
                    select p.user_id as id,p.nickname,f.accepted as friends,f.sender=v_uid as outgoing,
                           t.lo is not null as thread,greatest(f.created_at,t.touched_at) as recent
                    from (
                        select case when f.lo=v_uid then f.hi else f.lo end id from horizon_chat_private.social_friends f where v_uid in (f.lo,f.hi)
                        union
                        select case when t.lo=v_uid then t.hi else t.lo end id from horizon_chat_private.social_threads t where v_uid in (t.lo,t.hi)
                    ) a
                    join horizon_chat_private.profiles p on p.user_id=a.id
                    left join horizon_chat_private.social_friends f on f.lo=least(v_uid,a.id) and f.hi=greatest(v_uid,a.id)
                    left join horizon_chat_private.social_threads t on t.lo=least(v_uid,a.id) and t.hi=greatest(v_uid,a.id)
                    where horizon_chat_private.social_available(v_uid,a.id)
                    order by recent desc,p.user_id limit 64
                ) q),'[]'::jsonb),
            'invites',coalesce((
                select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(q) order by q.id desc)
                from (
                    select i.id,p.nickname,i.kind,i.sender=v_uid as outgoing,
                           case when i.state='pending' and i.expires_at<=v_now then 'expired' else i.state end as state,
                           case when i.state='pending' then greatest(0,ceil(extract(epoch from (i.expires_at-v_now))))::integer else 0 end as remaining
                    from horizon_chat_private.social_invites i
                    join horizon_chat_private.profiles p on p.user_id=case when i.sender=v_uid then i.recipient else i.sender end
                    where (i.sender=v_uid and i.created_at>v_now-interval '10 minutes'
                        or i.recipient=v_uid and i.state='pending' and i.expires_at>v_now)
                        and horizon_chat_private.social_available(v_uid,p.user_id)
                    order by i.id desc limit 24
                ) q),'[]'::jsonb));
    end if;

    if p_action='policy' then
        if p_text is null or p_text not in ('all','friends','nobody') then
            raise sqlstate 'PT400' using message='chat_social_invalid';
        end if;
        update horizon_chat_private.profiles set dm_policy=p_text where user_id=v_uid;
        return 'true'::jsonb;
    end if;

    if p_action='find' then
        if coalesce(pg_catalog.char_length(p_text),0) not between 2 and 24 then return '[]'::jsonb; end if;
        return coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(q) order by q.nickname)
            from (select p.user_id as id,p.nickname
                  from horizon_chat_private.profiles p
                  where pg_catalog.starts_with(pg_catalog.lower(p.nickname),pg_catalog.lower(p_text))
                      and horizon_chat_private.social_available(v_uid,p.user_id)
                  order by p.nickname,p.user_id limit 20) q),'[]'::jsonb);
    end if;

    if p_action='invite_answer' then
        select * into v_invite from horizon_chat_private.social_invites where id=p_id and recipient=v_uid for update;
        if not found or v_invite.state<>'pending' or v_invite.expires_at<=pg_catalog.clock_timestamp()
           or not horizon_chat_private.social_available(v_uid,v_invite.sender)
           or not exists (select 1 from horizon_chat_private.social_friends f
                    where f.lo=least(v_uid,v_invite.sender) and f.hi=greatest(v_uid,v_invite.sender) and f.accepted) then
            raise sqlstate 'PT409' using message='chat_invite_unavailable';
        end if;
        if p_answer is null or p_answer not in ('accepted','declined') then raise sqlstate 'PT400' using message='chat_social_invalid'; end if;
        update horizon_chat_private.social_invites set state=p_answer,answered_at=pg_catalog.clock_timestamp() where id=p_id;
        return pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object('state',p_answer,'kind',v_invite.kind,
            'reference',case when p_answer='accepted' then v_invite.target_ref end));
    end if;

    if not coalesce(horizon_chat_private.social_available(v_uid,p_peer),false) then
        raise sqlstate 'PT403' using message='chat_social_unavailable'; end if;
    v_lo:=least(v_uid,p_peer); v_hi:=greatest(v_uid,p_peer);
    if p_action='history' then
        return coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(q) order by q.id desc)
          from (select m.id,m.sender=v_uid as mine,m.body,m.created_at
                from horizon_chat_private.social_messages m
                where m.lo=v_lo and m.hi=v_hi and (p_id is null or m.id<p_id)
                order by m.id desc limit 24) q),'[]'::jsonb);
    end if;

    -- Stable pair ordering serializes simultaneous requests, thread starts and invite writes.
    perform 1 from horizon_chat_private.profiles p where p.user_id in (v_lo,v_hi) order by p.user_id for update;
    if not coalesce(horizon_chat_private.social_available(v_uid,p_peer),false) then
        raise sqlstate 'PT403' using message='chat_social_unavailable'; end if;
    if p_action='friend' then
        insert into horizon_chat_private.social_friends(lo,hi,sender) values(v_lo,v_hi,v_uid)
            on conflict (lo,hi) do nothing;
        return 'true'::jsonb;
    elsif p_action='friend_answer' then
        if p_answer='accepted' then
            update horizon_chat_private.social_friends set accepted=true
                where lo=v_lo and hi=v_hi and sender=p_peer and not accepted;
        elsif p_answer='declined' then
            delete from horizon_chat_private.social_friends
                where lo=v_lo and hi=v_hi and sender=p_peer and not accepted;
        else raise sqlstate 'PT400' using message='chat_social_invalid'; end if;
        return pg_catalog.to_jsonb(found);
    elsif p_action='friend_remove' then
        delete from horizon_chat_private.social_friends where lo=v_lo and hi=v_hi;
        return pg_catalog.to_jsonb(found);
    elsif p_action='send' then
        p_text:=pg_catalog.btrim(p_text);
        if coalesce(pg_catalog.char_length(p_text),0) not between 1 and 1500 or pg_catalog.octet_length(p_text)>6000 then
            raise sqlstate 'PT400' using message='chat_invalid_message';
        end if;
        if not exists (select 1 from horizon_chat_private.social_threads where lo=v_lo and hi=v_hi) then
            select dm_policy into v_prefs from horizon_chat_private.profiles where user_id=p_peer;
            if v_prefs<>'all' and (v_prefs<>'friends' or not exists (
                select 1 from horizon_chat_private.social_friends where lo=v_lo and hi=v_hi and accepted)) then
                raise sqlstate 'PT403' using message='chat_social_unavailable';
            end if;
            insert into horizon_chat_private.social_threads(lo,hi) values(v_lo,v_hi);
        end if;
        -- Abuse guard: generous burst ceiling; unrelated to the transport's content bound.
        if (select count(*) from (select 1 from horizon_chat_private.social_messages where sender=v_uid
                and created_at>v_now-interval '1 minute' limit 60) recent)>=60 then
            raise sqlstate 'PT429' using message='chat_rate_limit';
        end if;
        insert into horizon_chat_private.social_messages(lo,hi,sender,body) values(v_lo,v_hi,v_uid,p_text) returning * into v_message;
        update horizon_chat_private.social_threads set touched_at=v_message.created_at where lo=v_lo and hi=v_hi;
        return pg_catalog.jsonb_build_object('id',v_message.id,'mine',true,'body',v_message.body,'created_at',v_message.created_at);
    elsif p_action='invite_send' then
        if p_answer is null or p_answer not in ('world','server') or p_text is null
               or (p_text collate pg_catalog."C") !~ '^[A-Za-z0-9_~-]{16,128}$' then
            raise sqlstate 'PT400' using message='chat_social_invalid'; end if;
        if not exists (select 1 from horizon_chat_private.social_friends where lo=v_lo and hi=v_hi and accepted) then
            raise sqlstate 'PT403' using message='chat_social_unavailable'; end if;
        if exists (select 1 from horizon_chat_private.social_invites i where i.sender=v_uid and i.recipient=p_peer
                   and i.state='pending' and i.expires_at>v_now)
           or (select count(*) from (select 1 from horizon_chat_private.social_invites i where i.sender=v_uid
                   and i.created_at>v_now-interval '1 minute' limit 12) r)>=12 then
            raise sqlstate 'PT429' using message='chat_rate_limit'; end if;
        insert into horizon_chat_private.social_invites(sender,recipient,kind,target_ref,created_at,expires_at)
            values(v_uid,p_peer,p_answer,p_text,v_now,v_now+interval '60 seconds') returning * into v_invite;
        return pg_catalog.jsonb_build_object('id',v_invite.id,'state','pending');
    end if;
    raise sqlstate 'PT400' using message='chat_social_invalid';
end;
$$;
revoke all on function public.chat_social(text,uuid,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.chat_social(text,uuid,text,bigint,text) to authenticated;
notify pgrst,'reload schema';
commit;
