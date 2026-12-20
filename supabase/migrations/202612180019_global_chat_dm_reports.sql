-- 019: only a deliberately submitted message is copied to the reviewer queue.
begin;
create table horizon_chat_private.dm_report_reviewer (
    singleton boolean primary key default true check (singleton),
    user_id uuid not null references horizon_chat_private.owners(user_id) on delete cascade
);
create table horizon_chat_private.dm_reports (
    id bigint generated always as identity primary key,
    message_id bigint not null references horizon_chat_private.social_messages(id) on delete cascade,
    reporter_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    author_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    body text not null,
    reason text check (pg_catalog.char_length(reason)<=300 and pg_catalog.octet_length(reason)<=1200),
    submitted_at timestamptz not null default pg_catalog.clock_timestamp(),
    reviewed_at timestamptz,
    unique (message_id,reporter_id), check (author_id<>reporter_id)
);
alter table horizon_chat_private.dm_report_reviewer enable row level security;
alter table horizon_chat_private.dm_reports enable row level security;
revoke all on horizon_chat_private.dm_report_reviewer,horizon_chat_private.dm_reports
    from public,anon,authenticated,service_role;
revoke all on sequence horizon_chat_private.dm_reports_id_seq from public,anon,authenticated,service_role;
create index dm_reports_by_reporter on horizon_chat_private.dm_reports(reporter_id,submitted_at desc);
create index dm_reports_pending on horizon_chat_private.dm_reports(id desc) where reviewed_at is null;

create function horizon_chat_private.can_review_dm_reports(p_uid uuid) returns boolean
language sql stable security invoker set search_path = '' as $$
    select exists(select 1 from horizon_chat_private.dm_report_reviewer r
        where r.singleton and r.user_id=p_uid)
       and not exists(select 1 from horizon_chat_private.chat_bans b where b.user_id=p_uid)
$$;
revoke all on function horizon_chat_private.can_review_dm_reports(uuid)
    from public,anon,authenticated,service_role;

create function public.chat_dm_report_access() returns boolean
language sql stable security definer set search_path = '' as $$
    select horizon_chat_private.can_review_dm_reports(horizon_chat_private.require_actor())
$$;

create function public.chat_report_dm(p_message_id bigint,p_reason text default null)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_message horizon_chat_private.social_messages%rowtype;
begin
    -- Serialize duplicate/rate checks for this authenticated reporting account.
    perform 1 from horizon_chat_private.profiles p where p.user_id=v_uid for update;
    if not found then raise sqlstate 'PT403' using message='chat_dm_report_unavailable'; end if;

    select m.* into v_message from horizon_chat_private.social_messages m
       where m.id=p_message_id and v_uid in (m.lo,m.hi) and m.sender<>v_uid
         and horizon_chat_private.social_available(v_uid,m.sender);
    if not found then raise sqlstate 'PT403' using message='chat_dm_report_unavailable'; end if;
    p_reason:=nullif(pg_catalog.btrim(p_reason),'');
    if pg_catalog.char_length(p_reason)>300 or pg_catalog.octet_length(p_reason)>1200 then
        raise sqlstate 'PT400' using message='chat_invalid_report'; end if;
    if exists (select 1 from horizon_chat_private.dm_reports r where r.message_id=p_message_id and r.reporter_id=v_uid) then
        return false;
    end if;
    if (select count(*) from (select 1 from horizon_chat_private.dm_reports r where r.reporter_id=v_uid
           and submitted_at>pg_catalog.clock_timestamp()-interval '1 hour' limit 20) q)>=20 then
        raise sqlstate 'PT429' using message='chat_rate_limit';
    end if;
    insert into horizon_chat_private.dm_reports(message_id,reporter_id,author_id,body,reason)
        values(v_message.id,v_uid,v_message.sender,v_message.body,p_reason)
        on conflict (message_id,reporter_id) do nothing;
    return found;
end;
$$;

create function public.chat_dm_reports(p_before_id bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    if not horizon_chat_private.can_review_dm_reports(v_uid) then
        raise sqlstate 'PT403' using message='chat_dm_report_reviewer_required'; end if;
    return coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(q) order by q.id desc)
       from (select r.id,r.body,r.reason,r.submitted_at
             from horizon_chat_private.dm_reports r
             where r.reviewed_at is null and (p_before_id is null or r.id<p_before_id)
             order by r.id desc limit 24) q),'[]'::jsonb);
end;
$$;

create function public.chat_review_dm_report(p_report_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    if not horizon_chat_private.can_review_dm_reports(v_uid) then
        raise sqlstate 'PT403' using message='chat_dm_report_reviewer_required'; end if;
    update horizon_chat_private.dm_reports
        set reviewed_at=pg_catalog.clock_timestamp()
        where id=p_report_id and reviewed_at is null;
    return found;
end;
$$;
revoke all on function public.chat_dm_report_access(),public.chat_report_dm(bigint,text),
    public.chat_dm_reports(bigint),public.chat_review_dm_report(bigint)
    from public,anon,authenticated,service_role;
grant execute on function public.chat_dm_report_access(),public.chat_report_dm(bigint,text),
    public.chat_dm_reports(bigint),public.chat_review_dm_report(bigint) to authenticated;
notify pgrst,'reload schema';
commit;
