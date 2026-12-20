# Private message reports (019)

Apply after 015 (friend/DM schema) on staging first. 017 (warnings) and 018
(DM styling) are not dependencies. Existing reports, user privileges and private
message APIs are unchanged. The new private queue initially has no reviewer.

Only a trusted database operator can assign the one reviewer. Verify that the
selected account is the intended person and that their UUID is already in
`horizon_chat_private.owners`. In a DB-owner session, run the following only
after filling in the verified UUID. The owner foreign key rejects any account
that is not already an owner; this does not create an owner or trust a client
supplied role. Reassigning replaces the previous reviewer.

```sql
insert into horizon_chat_private.dm_report_reviewer(singleton,user_id)
values (true,'REPLACE_WITH_VERIFIED_OWNER_UUID'::uuid)
on conflict (singleton) do update set user_id=excluded.user_id;
```

To disable access for everyone, the database operator can delete the singleton
row. Use controlled staging accounts to check that an unassigned owner cannot
list complaints. The UI can mark a report reviewed; it cannot fetch the rest of
a conversation, send a warning, or change authorization. Reports contain only
the reported message and optional reason in the review response. Each recipient
can report an eligible message once; more than 20 new reports per hour from
one account are rejected. No identifiers or private text belong in deployment
notes, logs, or diagnostics.
