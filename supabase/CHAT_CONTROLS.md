# Local chat controls and test contract

Build 28 already expects the public cutover (000006) and the one-row Realtime revision signal (000007). Their previously separate sources are included here to make a fresh, **isolated** database reproducible. Revision 000008 adds the new controls. No production migration, role membership, project key or test identity is part of the application.

The early 000002–000005 guest projections precede the privacy cutover. Never expose an intermediate schema to clients with existing history. For the test fixture, start with an empty database, mock Auth, the three API roles and an explicit-table publication named supabase_realtime. Apply 000001, then the synthetic cutover fixture, then 000002 through 000008 while the database is completely offline. The three checks for cutover, feed revision and controls run after 000008. The older smoke scripts target their matching migrations. A database already at 000007 only needs the subsequent delta after independent review.

## Data flow

- Only chat_send_public_message publishes to guests. The guest feed and guest player cards both check the server cutoff, guest_visible and moderated_at. Old chat_send_message posts stay signed-in only. Realtime carries a revision counter and never the message or profile.
- chat_get_profile includes the server-owned avatar mode. The app shows a first-use preview with the face switch on, and publishes only after the user continues. Prior removals stay off. Skin sync reads the local 8 × 8 face only while chat is open. An automatic write checks the current mode under lock. A prior custom image or opt-out wins over a stale automatic sync.
- chat_set_avatar accepts an explicit mode, canonical raw pixel Base64 and a sync flag. Custom images are square 32 × 32 RGBA thumbnails. Selecting another mode drops the previous image. Explicit null clears both. No photo metadata, full skin, device path or URL is stored on the server. Chat wallpaper and effects are separate device preferences.
- chat_list_hidden and chat_list_blocked use exclusive descending cursors in pages of 40. An active block also suppresses the blocked author's hidden messages. Restoration only deletes the viewer's own filter. Global moderation always wins.
- A row in the owner-managed private admins table is the only grant. The table starts empty. No client RPC can grant a role. The profile's is_admin flag controls presentation. Every queue and review RPC rechecks the verified Auth account and role row. Cosmetic prefixes and client claims confer no access.
- chat_admin_queue returns counts and reported messages, grouped by message, with one example reason and no reporter identity. chat_admin_review locks a reported message and marks its outstanding reports reviewed. A hide also sets moderated_at in that transaction. Retrying an already reviewed item returns false. Both feeds, player cards and the personal hidden list exclude moderated rows.

## Local verification

Run scripts/test-chat-controls.sh on a machine with Swift and Python. It parses the Swift sources, exercises production layout and callback logic, and runs the model against controlled responses. The harness substitutes OS and network boundaries in a temporary file. No real account or database connection is used.

For local SQL verification, run scripts/test-chat-database.mjs with Node and @electric-sql/pglite 0.6.3 installed locally. This starts an in-memory PostgreSQL database and ignores connection environment variables. The fixture never contacts Supabase.

For device verification, open chat from the launcher and check the first settings tap, logout and Google relogin. Drag the grabber, close, reopen and restart, then rotate. Check typing with the keyboard up, switching window sizes, large text, reduced motion and VoiceOver. Compare a guest and a signed-in test account on a controlled backend. Confirm hiding a report updates both feeds and collapsing chat disconnects the socket. Only the launcher header owns the Panorama shield placement.
