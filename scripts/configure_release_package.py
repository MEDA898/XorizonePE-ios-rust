"""Set explicit build metadata for a public Horizon PE package, never for a preview."""
import os
from pathlib import Path
import plistlib
import re
import sys
from urllib.parse import urlsplit

version = os.environ.get("HPE_RELEASE_VERSION", "")
build = os.environ.get("HPE_RELEASE_BUILD", "")
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or not re.fullmatch(r"[1-9][0-9]*",build):
    raise SystemExit("Set HPE_RELEASE_VERSION and HPE_RELEASE_BUILD explicitly.")
endpoint = os.environ.get("HPE_ASSISTANT_ENDPOINT","")
if endpoint:
    url = urlsplit(endpoint)
    if (url.scheme != "https" or not url.hostname or not url.hostname.endswith(".workers.dev")
        or url.path != "/v1/assistant" or url.username or url.password or url.port
        or url.query or url.fragment):
        raise SystemExit("Expected an approved HTTPS Workers AI gateway with exact /v1/assistant route.")
telemetry = os.environ.get("HPE_RELEASE_TELEMETRY","0")
if telemetry not in ("0","1"):
    raise SystemExit("HPE_RELEASE_TELEMETRY must be 0 or 1.")
p = Path(sys.argv[1])
with p.open("rb") as f:
    data = plistlib.load(f)
data.update(CFBundleDisplayName="Horizon PE",CFBundleShortVersionString=version,CFBundleVersion=build,
            HorizonReleaseChannel="release",HorizonReleaseTelemetryEnabled=telemetry=="1")
if endpoint:
    data["HorizonAssistantEndpoint"] = endpoint
else:
    data.pop("HorizonAssistantEndpoint",None)
with p.open("wb") as f:
    plistlib.dump(data,f)
