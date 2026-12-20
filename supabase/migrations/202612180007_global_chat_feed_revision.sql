-- Realtime invalidation for the explicitly public guest feed. Requires migration 000006.
begin;

do $$
begin
    if pg_catalog.to_regclass('horizon_chat_private.public_cutover') is null then
        raise exception 'Horizon chat 000006 public cutover is required';
    end if;
    if not exists (
        select 1 from pg_catalog.pg_publication p
        where p.pubname = 'supabase_realtime' and p.pubupdate and not p.puballtables
    ) then
        raise exception 'Expected a Supabase Realtime publication with UPDATE events and explicit tables';
    end if;
    if exists (
        select 1 from pg_catalog.pg_publication_tables p
        where p.pubname = 'supabase_realtime' and p.schemaname = 'horizon_chat_private'
    ) then
        raise exception 'Private chat tables must not be in the Supabase Realtime publication';
    end if;
end;
$$;

create table public.horizon_chat_feed_revision (
    id integer primary key check (id = 1),
    revision bigint not null check (revision >= 0)
);

alter table public.horizon_chat_feed_revision enable row level security;
revoke all on public.horizon_chat_feed_revision from public, anon, authenticated, service_role;
grant select on public.horizon_chat_feed_revision to anon, authenticated;
create policy horizon_chat_read_public_feed_revision on public.horizon_chat_feed_revision
for select to anon, authenticated using (id = 1);
insert into public.horizon_chat_feed_revision (id, revision) values (1, 0);

create function horizon_chat_private.bump_public_feed_revision() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
    v_cutoff timestamptz;
    v_old_id bigint;
    v_new_id bigint;
    v_affected_id bigint;
begin
    -- No signal for private writes, private removals or arbitrary repeated UPDATEs.
    if tg_op = 'INSERT' then
        if not new.guest_visible then return null; end if;
    elsif tg_op = 'DELETE' then
        if not old.guest_visible then return null; end if;
    elsif tg_op = 'UPDATE' then
        if not (old.guest_visible or new.guest_visible) then return null; end if;
        if row(old.id, old.author_id, old.body, old.created_at, old.guest_visible, old.moderated_at is null)
           is not distinct from
           row(new.id, new.author_id, new.body, new.created_at, new.guest_visible, new.moderated_at is null) then
            return null;
        end if;
    end if;

    select c.enabled_at into v_cutoff from horizon_chat_private.public_cutover c where c.singleton;
    if v_cutoff is null then return null; end if;

    if tg_op in ('UPDATE','DELETE') then
        if old.guest_visible and old.moderated_at is null and old.created_at >= v_cutoff then
            v_old_id := old.id;
        end if;
    end if;
    if tg_op in ('UPDATE','INSERT') then
        if new.guest_visible and new.moderated_at is null and new.created_at >= v_cutoff then
            v_new_id := new.id;
        end if;
    end if;
    v_affected_id := greatest(v_old_id, v_new_id);
    if v_affected_id is null or exists (
        select 1 from horizon_chat_private.messages m
        where m.guest_visible and m.moderated_at is null and m.created_at >= v_cutoff
          and m.id > v_affected_id
        order by m.id desc
        offset 39 limit 1
    ) then
        return null;
    end if;

    update public.horizon_chat_feed_revision set revision = revision + 1 where id = 1;
    return null; -- AFTER trigger: no row value is consumed.
end;
$$;
revoke all on function horizon_chat_private.bump_public_feed_revision()
from public, anon, authenticated, service_role;

create trigger horizon_chat_public_guest_feed_revision
after insert or delete or update of id, author_id, body, created_at, guest_visible, moderated_at
on horizon_chat_private.messages
for each row execute function horizon_chat_private.bump_public_feed_revision();

-- Add one public signal only; leave all existing unrelated publications alone.
alter publication supabase_realtime add table public.horizon_chat_feed_revision;
notify pgrst, 'reload schema';
commit;
