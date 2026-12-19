# Horizon PE chat: Google sign-in

Do not publish the alpha as a public release until sign-in and messaging pass on two ordinary Google accounts.

1. In Google Auth Platform, set up the consent screen for an External app. Use a project's own support email and request only openid, email and profile. Use Testing with explicit test users for the pilot; publish the consent app if required for ordinary users, following the Google Console prompts.
2. Create a Google OAuth client of type Web application. Copy the callback URL shown by the Supabase project's Google provider. It should be https://<project-ref>.supabase.co/auth/v1/callback. Register that as an authorized redirect URI in Google.
3. Enter the Google Client ID and Client Secret only in the Supabase Google provider configuration. Do not copy the secret into GitHub, the app or chat. Do not disable identity verification to get testing to work.
4. Add the exact URL dev.horizonpe.chat://oauth/callback to Supabase Auth URL Configuration's redirect allowlist. Do not add a wildcard. The app uses the Apple system authentication browser with PKCE.
5. Apply the guest/profile migrations in numerical order only to an authorized public room. 000002 makes eligible existing history readable as a guest. Check whether existing posts were intended for public reading; if not, do not apply it until there is an agreed safe history boundary. 000003–000005 add owner cosmetic prefixes and optional public facets. Nothing needs to be written in project release assets.

Test on iPhone: Google cancellation must leave guest mode intact; confirmed Google login, first nickname, send and receive on another account; sign out and still read public chat; login again with the same account; edit nickname and optional public bio; explicitly share/hide skin avatar; tap a public message author's profile; check that a badge assigned in Supabase appears in chat and after the launcher nick without conferring any rights.
