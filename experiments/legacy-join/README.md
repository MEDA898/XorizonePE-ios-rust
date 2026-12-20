# Private invite handoff

The additive bridge matches the separate 015 Swift interface. It has no production registration, external host, SQL, database credential, networking, release change or fallback to public LAN sharing. The local room is linked only in the combined check with the separate Horizon Lab source.

## Ownership

The social layer owns request and response UI. Its makeInvite callback receives only a kind, and join receives only the kind and opaque reference. A trusted provider must reserve one pending offer for the sender's active, already-authorized destination. The provider must bind the reference to exactly one actual social send and resolve the accepted row by ID, sender, intended recipient and kind. It must reject a duplicate mapping, guest, blocked or unfriended pair, inactive host, changed permissions, stale destination, replay or deadline beyond 60 seconds. A reference cannot grant access. The resolver is an injected service requirement. No live implementation or public registration is present.

The runtime supplies only allowed, already known destination IDs. The native bridge accepts no address or command. An engine's enter must validate access again, obey cancellation and the deadline, and report a matching playing admission only after the actual player has entered. Failed attempts are cancelled individually. Do not use the pinned engine's existing Start Sharing action, which can open a LAN listener.

When a real resolver and play transport are available, compile the social-015 Swift patch with the HPE_SOCIAL_015 condition. The owner calls HorizonSocialInvites.refresh with a bridge on a supported session and refresh(nil) on logout or teardown. Refresh on host, account or access changes. Keep both hooks nil when unsupported. Social acceptance is distinct from entering a game. The existing social menu lists both kinds when an issuer exists. The bridge rejects a mismatched kind before reserving anything.

## Verification

Run bash scripts/test-invite-bridge.sh in a tree containing all three source patches and the 015 UI. Alternatively pass paths to LauncherChatSocial.swift and experiments/legacy-native, in that order. The test compiles the actual callback declarations with Swift Foundation. An isolated resolver fixture supplies accepted rows. Two independent player poses share the same live Rust world, including guest movement and edits, host save/reopen, revoke and replay rejection. Unexpected references, swapped recipients, stale permits, unwanted destinations, account changes and server attempts lacking an actual joined event fail. The room is in-process only. No two-phone transport, private production service, remote server gameplay or iPhone rendering is verified.
