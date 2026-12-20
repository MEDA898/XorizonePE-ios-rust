# Global chat backend

For the current local schema, privacy cutover and moderation tests, see [Chat controls](CHAT_CONTROLS.md). The original setup notes below describe 000001 only and predate guest reading, Realtime and in-launcher moderation.

## Original 000001 design

One text channel for confirmed Horizon PE launcher users. Supabase Auth manages email/password and session refresh. The application gets only the project URL and publishable key, with the signed-in user's access token. Do not bundle the service role key, a database URL, SMTP credentials, or test users in the app. No Minecraft connection, attachments, DMs, presence, or Realtime subscriptions are part of this migration.

## Setup and review gates

1. Use a separate staging Supabase project first. Set email confirmation, leave anonymous sign-ins disabled, and arrange verified email delivery before any broad release. Public posting requires an email-confirmed account with a nickname.
2. Apply the migration as the database owner. Do not add `horizon_chat_private` to the Data API exposed schema list or to a Realtime publication. Only the seven invoker wrappers in `public` are advertised. Private tables have RLS enabled, no user policies, and no direct grants. The definer functions in the unexposed schema derive actor from Auth, pin an empty search path and qualify relations.
3. In a separate staging database, run `global_chat_smoke.sql` as owner with stop-on-error. It creates test rows inside a rolled-back transaction. Then test the API using two separate email-confirmed Auth users, plus publishable-key-only and unconfirmed sessions.
4. Before inviting the public, identify who reviews reports and publish chat rules, privacy/retention terms, and a moderation contact. Do not give the app admin access. Inspect reports through the project owner tools only. Moderators can set `horizon_chat_private.messages.moderated_at` on a flagged message and record review in `horizon_chat_private.reports.reviewed_at`. An admin can clear that timestamp if needed. No report contents are returned to clients.
5. Establish a retention/cleanup schedule separately before public use; the migration installs no timer. Deleting an Auth account cascades to its profile, authored messages and dependent records. Deleting old messages also deletes associated reports; resolve/moderate or retain relevant records according to the policy before pruning. Server rate limits are per account, not a substitute for public moderation or signup-abuse controls.

## REST contract

For each signed-in request, POST JSON to `/rest/v1/rpc/<name>`; use `apikey: <publishable key>` and `Authorization: Bearer <user access token>`. No endpoint accepts an author or client timestamps.

| RPC | Arguments | JSON response |
| --- | --- | --- |
| `chat_get_profile` | `{}` | Profile or null |
| `chat_set_nickname` | `p_nickname` | Profile |
| `chat_list_messages` | `p_before_id` optional exclusive numeric cursor; `p_limit` optional 1–100, default 40 | Messages newest ID first |
| `chat_send_message` | `p_body` | Message |
| `chat_report_message` | `p_message_id`, `p_reason` | Whether the report was accepted (duplicate returns true) |
| `chat_set_block` | `p_user_id`, `p_blocked` | Whether requested setting was applied |
| `chat_hide_message` | `p_message_id` | Whether personal hide is active |

Profile: `{"user_id":"<UUID>","nickname":"Alex"}`. Message: `{"id":42,"user_id":"<UUID>","nickname":"Alex","body":"Hi","created_at":"2026-12-18T19:31:10Z"}`. Nicknames are case-insensitively unique and may use Latin/Cyrillic, digits, underscore and hyphen (not first), length 3–24. Changing a nickname has a 24-hour cooldown; history shows the user's current nickname and stable public chat UUID. Do not send email to chat or include it in profile rows.

Status/keys: invalid input `400`; missing/anonymous/unconfirmed Auth `403 chat_auth_required` (unauthenticated at gateway may be `401`/permission denied); nickname needed or taken `409 chat_nickname_required/chat_nickname_taken`; cooldowns `429 chat_send_rate_limited/chat_report_rate_limited/chat_nickname_cooldown`. Bodies are single-line, 1–500 chars; no unauthenticated sends or direct writes. Server allows one send every 2 seconds and at most twenty in its rolling minute. Reports allow at most ten per hour per reporter; report before hiding/blocking the reported content.

Poll only while the UI is open and authenticated (for example 5 seconds with retry backoff), stop in background, and fetch an exclusive cursor on scroll. Render messages as plain text, never trusted markup. On a refreshed page, remove rows no longer visible (including moderator removals) instead of merging forbidden/deleted rows back into view. After block/hide, clear cached feed rows and reload. Do not retry an uncertain send automatically. Block filters that author's posts for the blocker only; personal hide is also viewer-only.

## Acceptance checks

- Sign up/log in and confirm email using real Auth in staging. Restart to verify session restore and profile load. Sign out and ensure polling stops and cache clears.
- Send and receive across two iPhones or simulator installations. Verify newest first, paging, scroll position, emoji/Cyrillic, no visible email and no client-controlled attribution.
- Parallel sends for one signed-in actor should accept only one within the two-second window; exercise the rolling minute with waits. Verify that errors leave composer recoverable.
- From the second installation report, block, unblock and hide. Inspect owner report once; mark as reviewed/hide globally and refresh both accounts.
- Call RPCs directly with unauthenticated, unconfirmed and confirmed users. Attempt direct table reads/writes and report listing: all must fail. Confirm private helper is not advertised, and no secrets are present in an exported build.

## Horizon PE build variables

For a private iPhone test, set repository Actions variables `HORIZON_CHAT_URL` and `HORIZON_CHAT_PUBLISHABLE_KEY` to the staging project's HTTPS URL and **publishable** key. If both are unset, the chat panel reports that it is not connected and sends no requests. One missing value or a secret-looking key stops packaging without printing any key. Enable email confirmation and configure the production email provider before public signup. The game and offline profile do not depend on these variables.
