"""Inject ONLY public chat settings into this build's Info.plist."""
import os
from pathlib import Path
import plistlib
import re
import sys
from urllib.parse import urlsplit

require_chat = "--require-chat" in sys.argv[1:]
args = [arg for arg in sys.argv[1:] if arg != "--require-chat"]
path = Path(args[0] if args else "ios/Info.plist")
address = os.environ.get("HORIZON_CHAT_URL", "").strip()
key = os.environ.get("HORIZON_CHAT_PUBLISHABLE_KEY", "").strip()
with path.open("rb") as source:
    plist = plistlib.load(source)

if require_chat and (not address or not key):
    raise SystemExit("Both Horizon chat build variables are required.")

if not address and not key:
    plist.pop("HorizonChatURL", None)
    plist.pop("HorizonChatPublishableKey", None)
    print("Chat is not configured in this build.")
elif not address or not key:
    raise SystemExit("Set both public chat build variables, or leave both blank.")
else:
    url = urlsplit(address)
    if (url.scheme != "https" or not re.fullmatch(r"[a-z0-9]{20}\.supabase\.co", url.netloc)
            or url.path not in ("", "/") or url.query or url.fragment):
        raise SystemExit("Chat URL must be a hosted Supabase project HTTPS address without a path.")
    if not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]{10,130}", key):
        raise SystemExit("Use only a Supabase publishable key; no secret or service-role key.")
    plist["HorizonChatURL"] = "https://" + url.netloc
    plist["HorizonChatPublishableKey"] = key
    print("Chat public build configuration included.")

with path.open("wb") as target:
    plistlib.dump(plist, target, sort_keys=False)
