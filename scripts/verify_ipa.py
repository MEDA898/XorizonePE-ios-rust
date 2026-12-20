"""Check the actual unsigned archive produced by ditto, after packaging."""
from pathlib import Path
import hashlib, json, os, plistlib, struct, sys, zipfile

root = Path(__file__).resolve().parents[1]
prefix = "Payload/HorizonPE.app/"

def png(data):
    assert data.startswith(b"\x89PNG\r\n\x1a\n")
    return struct.unpack(">IIBB", data[16:26])

with zipfile.ZipFile(sys.argv[1]) as ipa:
    assert ipa.testzip() is None
    names = ipa.namelist()
    assert len(set(names)) == len(names)
    assert [n for n in names if n.endswith(".app/Info.plist")] == [prefix+"Info.plist"]
    def read(name):
        return ipa.read(prefix+name)
    info = plistlib.loads(read("Info.plist"))
    chat_url = os.environ.get("HORIZON_CHAT_URL", "").strip().rstrip("/")
    chat_key = os.environ.get("HORIZON_CHAT_PUBLISHABLE_KEY", "").strip()
    if chat_url or chat_key:
        assert chat_url and chat_key, "Chat configuration incomplete"
        assert info.get("HorizonChatURL") == chat_url, "IPA is missing the expected chat URL"
        assert info.get("HorizonChatPublishableKey") == chat_key, "IPA is missing the expected public chat key"
        print("IPA chat settings verified.")
    expected = dict(CFBundleIdentifier="dev.horizonpe.ios", CFBundleDisplayName="Horizon PE Preview 34",
                    CFBundleName="Horizon PE", CFBundleExecutable="HorizonPE",
                    CFBundleShortVersionString="0.24.17", CFBundleVersion="34",
                    HorizonReleaseChannel="alpha")
    public_release = os.environ.get("HPE_PUBLIC_RELEASE", "0") == "1"
    if public_release:
        expected.update(CFBundleDisplayName="Horizon PE",
                        CFBundleShortVersionString=os.environ["HPE_RELEASE_VERSION"],
                        CFBundleVersion=os.environ["HPE_RELEASE_BUILD"],
                        HorizonReleaseChannel="release")
        assert not any(n.startswith(prefix+"LabResources/") for n in names)
        assert info.get("HorizonAssistantEndpoint", "") == os.environ.get("HPE_ASSISTANT_ENDPOINT", "")
        assert info.get("HorizonReleaseTelemetryEnabled", False) == (os.environ.get("HPE_RELEASE_TELEMETRY", "0") == "1")
    assert any("dev.horizonpe.chat" in entry.get("CFBundleURLSchemes", []) for entry in info.get("CFBundleURLTypes", [])), "Missing Google callback scheme"
    for key, value in expected.items():
        assert info[key] == value, key
    assert ipa.getinfo(prefix+"HorizonPE").file_size > 0
    assert info["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"] == ["AppIcon60x60"]
    icon = read("Icon.png")
    assert icon == (root/"Assets.xcassets/AppIcon.appiconset/Icon.png").read_bytes()
    assert png(icon) == (1024,1024,8,2)
    for scale in [2,3]:
        w,h,_,kind = png(read(f"AppIcon60x60@{scale}x.png"))
        assert w == h == scale*60 and kind == 2
    for name in ["SplashLandscape.png", "SplashPortrait.png", "Valley.png"]:
        image = read(name)
        assert image == (root/"Artwork"/name).read_bytes()
        w,h,_,_ = png(image)
        assert (w > h) == (name == "SplashLandscape.png")
    # Each tile must have its own packaged artwork, without a fallback to another preset.
    wallpapers = ["Orchard.png", "Twilight.png", "Blossom.png", "Valley.png"]
    digests = set()
    for name in wallpapers:
        art = read(name)
        assert art == (root/"Artwork"/name).read_bytes(), name
        w, h, _, _ = png(art)
        assert w > 0 and h > 0, name
        digests.add(hashlib.sha256(art).digest())
    assert len(digests) == len(wallpapers), "Duplicate wallpaper presets"
    if not public_release:
        assert json.loads(read("LabResources/horizon-resources.json"))["voxel_fixture"] == "render-loader-v1"
    assert not any(n.lower().endswith(".zip") or "/java-resources-" in n or "/saves/" in n for n in names)
    assert read("Horizon-LICENSE.txt") and read("THIRD_PARTY_NOTICES.md") and read("HorizonPE-LICENSE.txt") and read("self_cell-LICENSE.txt")
    print(json.dumps({**expected, "iconSHA256": hashlib.sha256(icon).hexdigest(),
                      "icon": "1024x1024 RGB, 120/180 px", "crc": "OK"},indent=2))
