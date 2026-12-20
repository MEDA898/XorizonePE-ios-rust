# Horizon PE chat moderation, migration 009

Apply only after 008, using the same trusted database owner and keeping
`horizon_chat_private` outside the Data API and Realtime publication. Test first
against a disposable database. This repository change runs no deployment.

## Before enrollment

The owners table starts empty. Existing rows in `admins` keep the combined
statistics / reports queue and review actions, including hiding a reported
message on review. They gain no owner, general hide, restore or chat ban rights.
The old admin UI on 008 servers remains available. A client on 008 cannot show
009 controls, block labels or the Telegram notice. On a 009 server its sends,
feed, cards, reports and personal restoration are still checked. An old client's
combined queue requires both read rights. Use an updated app for partial roles.

## Database owner enrollment plan

1. Have the project operator and each intended owner verify the authenticated
   account UUID out of band against a confirmed account and the existing chat
   profile. Review the exact list together, including a recovery owner where
   appropriate. Do not select by nickname, prefix, badge, claimed JWT role or
   existing administrator status. Keep the approved UUIDs out of repository files.
2. In a separate reviewed transaction as the database owner, insert the approved
   UUIDs into `horizon_chat_private.owners(user_id)` using bound UUID parameters.
   Verify the exact set and count before committing. A blocked or unconfirmed
   account is rejected. No application role, including an enrolled owner, has
   write access to this table. No client RPC enrolls an owner.
3. Refresh the verified owners' profiles. Confirm their directory and grants in
   the launcher, and confirm ordinary accounts cannot open them. Review old
   delegates individually before changing any grants.
4. For rotation, enroll and verify a successor before removing an old owner in
   a separate reviewed database transaction. A former owner's existing delegate
   row, if present, survives rotation. Check it explicitly. There is a last-owner
   delete guard and account deletion is restricted while enrolled. Keep database
   recovery access independent of the app. A database superuser can change the
   schema and must still follow this review process.

## Effective access

The owner's directory binds a selected profile UUID to one capability per
request. All decisions use the server session. Direct hide and block take a
message ID, unblock takes the specific ban ID. Authors cannot undo moderation on
their own messages. A delegate cannot block another administrator or an owner.
Owners cannot be blocked. Changing a ban does not change hidden messages.
A standalone hide leaves unresolved complaints pending until restoration.
The review-and-hide operation closes them in one transaction.

| Capability | Additional required access |
| --- | --- |
| stats, reports, hidden, blocked | Independent read sections |
| review | reports |
| hide_reported | reports and review, only in a combined review |
| hide | Direct hide. Also permits review-and-hide alongside reports and review |
| restore | hidden |
| block | Direct from a visible message. Reports access also opens the complaint card |
| unblock | blocked |

The private audit log records actor, target, time and action without copying
message text. Hidden history is restricted and omits the viewer's own messages.
The original public opt-in and cutover checks remain in force on restoration.
Only a change affecting the current guest window emits a public revision.

## Verification

Run `scripts/test-chat-database.mjs` with PGlite installed in a disposable Node
project. It creates in-memory roles and synthetic fixtures, runs migrations in
order and rolls test changes back. Use `bash scripts/test-chat-controls.sh` with
Swift for the layout, callback and fake transport checks. An iOS SDK build and
real UI testing are separate checks. Check reduced motion and transparency,
VoiceOver, text sizes, keyboard, rotation and the two independent wallpapers on
iOS. Do not use any of the fixture SQL against production.
