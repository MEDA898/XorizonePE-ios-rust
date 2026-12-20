begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000401','page1@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname,avatar_mode,custom_avatar,custom_avatar_hd)
values ('00000000-0000-4000-8000-000000000401','Paged','custom',
replace(encode(decode(repeat('ffffffff',1024),'hex'),'base64'),E'\n',''),
replace(encode(decode(repeat('ffffffff',4096),'hex'),'base64'),E'\n',''));
insert into horizon_chat_private.messages(author_id,body,guest_visible)
select '00000000-0000-4000-8000-000000000401','page-public-'||i,true from generate_series(1,60) i;
insert into horizon_chat_private.messages(author_id,body,guest_visible) values
 ('00000000-0000-4000-8000-000000000401','page-private',false),
 ('00000000-0000-4000-8000-000000000401','page-moderated',true);
update horizon_chat_private.messages set moderated_at=now() where body='page-moderated';
set local role anon;
do $$
declare
    page jsonb;
    row jsonb;
    cursor bigint := null;
    id bigint;
    seen integer:=0;
begin
    loop
        page:=public.chat_guest_page(cursor);
        if octet_length(page::text)>150000 or (select count(*) from jsonb_object_keys(page->'avatars'))<>1 then
            raise exception 'HD thumbnail not deduplicated or over budget'; end if;
        for row in select * from jsonb_array_elements(page->'messages') loop
            id:=(row->>'id')::bigint;
            if (cursor is not null and id>=cursor) or row ? 'user_id' or row ? 'custom_avatar_hd'
              or row->>'body' not like 'page-public-%' then raise exception 'guest row privacy/order'; end if;
            if length(page->'avatars'->>(page->'avatar_refs'->>(id::text))) is distinct from 21848 then
                raise exception 'visible row lost HD avatar'; end if;
            cursor:=id;
            seen:=seen+1;
        end loop;
        exit when not (page->>'has_older')::boolean;
    end loop;
    if seen<>60 then raise exception 'guest paging lost rows: %',seen; end if;
    if has_function_privilege(current_user,'public.chat_member_page(bigint)','execute') then
        raise exception 'guest can read member page'; end if;
end;
$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000401',true);
do $$
declare
    f jsonb := public.chat_member_page(null);
    cursor bigint;
    seen integer := 0;
begin
    if f#>>'{profile,nickname}' is distinct from 'Paged'
        or not (f->'messages' @> '[{"body":"page-private"}]')
        or not (f->'messages' @> '[{"moderation_hidden":true}]')
        or f::text like '%page-moderated%' then raise exception 'member controls/tombstone lost'; end if;
    if octet_length(public.chat_member_feed()::text) <= 512000 then
        raise exception 'legacy transport-cap fixture did not exceed cap';
    end if;
    loop
        if octet_length(f::text)>160000 then raise exception 'member page exceeded budget'; end if;
        seen:=seen+jsonb_array_length(f->'messages');
        exit when not (f->>'has_older')::boolean;
        cursor:=(f->'messages'->-1->>'id')::bigint;
        f:=public.chat_member_page(cursor);
    end loop;
    if seen<62 then raise exception 'member paging lost rows'; end if;
end;
$$;
rollback;
