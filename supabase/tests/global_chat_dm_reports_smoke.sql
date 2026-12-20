begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000701','dmreport-a@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000702','dmreport-b@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000703','dmreport-c@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000704','dmreport-d@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname) values
 ('00000000-0000-4000-8000-000000000701','ReportRecipient'),
 ('00000000-0000-4000-8000-000000000702','ReportAuthor'),
 ('00000000-0000-4000-8000-000000000703','ReportReviewer'),
 ('00000000-0000-4000-8000-000000000704','ReportOtherOwner');
insert into horizon_chat_private.owners values
 ('00000000-0000-4000-8000-000000000703'),('00000000-0000-4000-8000-000000000704');

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000702',true);
select set_config('fixture.report_m1',public.chat_social('send','00000000-0000-4000-8000-000000000701','reported-only-marker')->>'id',true);
select set_config('fixture.report_m2',public.chat_social('send','00000000-0000-4000-8000-000000000701','unreported-neighbor-marker')->>'id',true);
do $$
begin
    begin
        perform public.chat_report_dm(current_setting('fixture.report_m1')::bigint,'sender');
        raise exception 'sender reported own message';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000704',true);
do $$
begin
    if public.chat_dm_report_access() then raise exception 'unassigned owner had reviewer access'; end if;
    begin
        perform public.chat_report_dm(current_setting('fixture.report_m1')::bigint,'outsider');
        raise exception 'outsider reported a nonparticipant message';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000701',true);
do $$
begin
    if not public.chat_report_dm(current_setting('fixture.report_m1')::bigint,'  synthetic reason  ')
       or public.chat_report_dm(current_setting('fixture.report_m1')::bigint,'duplicate') then
        raise exception 'recipient failed or duplicate created';
    end if;
    if public.chat_dm_report_access() then raise exception 'reporter had reviewer access'; end if;
    perform public.chat_set_block('00000000-0000-4000-8000-000000000702',true);
    begin
        perform public.chat_report_dm(current_setting('fixture.report_m2')::bigint);
        raise exception 'invisible message reported';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;

reset role;
do $$
begin
    if (select count(*) from horizon_chat_private.dm_reports)<>1 then raise exception 'duplicate stored'; end if;
end;
$$;
insert into horizon_chat_private.dm_report_reviewer(user_id) values ('00000000-0000-4000-8000-000000000703');
set local role authenticated;
do $$
declare u uuid;
begin
    foreach u in array array['00000000-0000-4000-8000-000000000701','00000000-0000-4000-8000-000000000702',
                             '00000000-0000-4000-8000-000000000704']::uuid[] loop
        perform set_config('request.jwt.claim.sub',u::text,true);
        if public.chat_dm_report_access() then raise exception 'unexpected access'; end if;
        begin
            perform public.chat_dm_reports();
            raise exception 'non-reviewer read queue';
        exception when sqlstate 'PT403' then null;
        end;
        begin
            perform public.chat_review_dm_report(1);
            raise exception 'non-reviewer closed report';
        exception when sqlstate 'PT403' then null;
        end;
    end loop;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000703',true);
do $$
declare
    q jsonb:=public.chat_dm_reports();
    r jsonb:=q->0;
begin
    if not public.chat_dm_report_access() or jsonb_array_length(q)<>1
       or r->>'body' is distinct from 'reported-only-marker'
       or r->>'reason' is distinct from 'synthetic reason'
       or r-array['id','body','reason','submitted_at']<>'{}'::jsonb
       or q::text like '%unreported-neighbor-marker%' then
       raise exception 'reviewer saw wrong content';
    end if;
    if not public.chat_review_dm_report((r->>'id')::bigint) then
        raise exception 'review transition failed'; end if;
    q:=public.chat_dm_reports();
    if q<>'[]'::jsonb then raise exception 'reviewed report remained visible'; end if;
end;
$$;
reset role;
set local role anon;
do $$
begin
    if has_function_privilege(current_user,'public.chat_report_dm(bigint,text)','execute')
       or has_function_privilege(current_user,'public.chat_dm_reports(bigint)','execute') then
        raise exception 'guest granted private route'; end if;
end;
$$;
rollback;
