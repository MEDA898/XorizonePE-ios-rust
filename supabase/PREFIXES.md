# Owner-only cosmetic chat badges

In 000008 the shield and admin label come only from the private server role. The display labels Создатель, Сооснователь and Тестер are cosmetic.

Apply migration 000003 only after 000001 and 000002. In the project owner's SQL Editor, replace the example UUID with the existing chat profile's exact Auth User UID from Authentication → Users. The account must have already chosen a nickname. Do not copy users' email addresses to public fields.

```sql
-- Inspect the matching registered chat profile before setting anything.
select user_id, nickname, chat_prefix
from horizon_chat_private.profiles
where user_id = '00000000-0000-0000-0000-000000000000'::uuid;

-- Grant or replace a decorative badge.
update horizon_chat_private.profiles set chat_prefix = 'Тестер'
where user_id = '00000000-0000-0000-0000-000000000000'::uuid
returning user_id, nickname, chat_prefix;

-- Remove the badge.
update horizon_chat_private.profiles set chat_prefix = null
where user_id = '00000000-0000-0000-0000-000000000000'::uuid
returning user_id, nickname, chat_prefix;
```

These three snippets are alternatives, not one batch: run the lookup, then only the applicable update. No device API may change badge state. The accepted label is 1–16 characters using Latin/Cyrillic, digits, underscore or hyphen (last two not first); no spaces, punctuation markup or formatting. Badges have **no permissions at all**. Show them separately from user-controlled nicknames and never make an authorization decision from the text. A badge change is public and applies to previous messages on feed refresh. Only the badge text is added to guest payloads; do not make a player card public from Auth identity fields.
