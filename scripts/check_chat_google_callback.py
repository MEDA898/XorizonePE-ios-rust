"""Run the production response parser in Swift with synthetic callback URLs."""
from pathlib import Path
import shutil
import tempfile
import subprocess

source = Path("ios/LauncherChatService.swift").read_text()
enum_start = source.index("    private enum GoogleCallbackIssue")
enum_end = source.index("\n    private static func googleFailureMessage", enum_start)
method_start = source.index("    static func googleCode(from returned:")
method_end = source.index("\n    private func keep", method_start)
harness = (
    "import Foundation\nstruct Harness {\n"
    '    static let googleScheme = "dev.horizonpe.chat"\n'
    + source[enum_start:enum_end] + "\n"
    + source[method_start:method_end] + "\n}\n"
    + """
let callback = "dev.horizonpe.chat://oauth/callback"
let success = [
    ("?code=known-example", "known-example"),
    ("?code=known-example&extra=1&state=unused", "known-example"),
    ("?extra=value&code=known-example#", "known-example"),
    ("?code=known-example#sb=", "known-example"),
    ("?code=opaque%2Btest%2Fvalue%3D", "opaque+test/value=")
]
for (suffix, expected) in success {
    let parsed = try Harness.googleCode(from: URL(string: callback + suffix)!)
    precondition(parsed == expected)
}
let refused = [
    callback + "?code=one&code=two",
    callback + "?code=one&CODE=two",
    callback + "?code=one&error=access_denied",
    callback + "?code=one&access_token=no",
    callback + "?code=one#refresh_token=no",
    callback + "?code=%0A",
    callback + "?code=",
    callback + "?error=access_denied&error_code=access_denied#error=access_denied&sb=",
    "dev.horizonpe.chat://different/callback?code=one",
    "dev.horizonpe.chat://oauth/different?code=one",
    "dev.horizonpe.chat://name@oauth/callback?code=one",
    "dev.horizonpe.chat://oauth:443/callback?code=one"
]
for value in refused {
    do {
        _ = try Harness.googleCode(from: URL(string: value)!)
        preconditionFailure("An unexpected synthetic callback was accepted")
    } catch {}
}
print("PASS: Google callback parser accepted five valid responses and refused twelve invalid responses")
"""
)
with tempfile.TemporaryDirectory() as tmp:
    script = Path(tmp) / "main.swift"
    script.write_text(harness)
    swift = ["xcrun", "swift"] if shutil.which("xcrun") else ["swift"]
    subprocess.run([*swift, str(script)], check=True)
