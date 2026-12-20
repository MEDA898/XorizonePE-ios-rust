-- Load solely in an isolated test database before applying the cutover bundle.
insert into auth.users (id,email,email_confirmed_at)
values ('d1030981-6ba0-4b13-9103-000000000061','cutover-example-a@example.invalid',now()),
       ('d1030981-6ba0-4b13-9103-000000000062','cutover-example-b@example.invalid',now());
set role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000061',false);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000061","role":"authenticated"}',false);
select public.chat_set_nickname('CutoverAlpha');
select public.chat_send_message('Precutover authenticated only');
reset role;
