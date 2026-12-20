# Opt-in public player card

These notes cover 000004. See [Chat controls](CHAT_CONTROLS.md) for the subsequent guest cutoff, avatar modes and current privacy behavior.

- `chat_set_skin_face({p_skin_face: String | null})` and `chat_set_bio({p_bio: String | null})` always target the signed-in, email-confirmed account with a nickname. Clear by sending an explicit JSON null, not omission. Full response and the own profile RPC: `{user_id,nickname,skin_face,bio}`.
- `skin_face` is exactly 8×8 straight-alpha RGBA, row-major from the top left: 256 raw bytes and 344 padded canonical Base64 characters, no data URL or line breaks. Only upload on the player's explicit choice. Do not send full skins, texture URLs, or Auth metadata.
- `bio` is a public single line, trimmed at the ends. Up to 160 server-side Unicode characters; reject line breaks/control/bidi marks. Render text literally. No private information is automatically provided. Changing either non-null facet has a separate 30-second cooldown; clearing either is immediate.
- Message rows have nullable `skin_face`, but no repeated `bio`. On tapping a message, call `chat_get_player_card({p_message_id:Int64})`; returns `{nickname,prefix,skin_face,bio}` or null. No UUID or email. Guests can only look up cards from the 40 newest globally visible messages. Signed-in viewers respect the existing hide/block filters. Moderated messages give no card.
- Refresh the feed/card after edits and clear cached data after hiding/moderation or account changes. Clearing removes the fields from subsequent server responses; it cannot erase screenshots or copies previously made by other users.
