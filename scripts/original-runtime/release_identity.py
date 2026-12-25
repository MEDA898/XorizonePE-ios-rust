"""Strict packaging identity, anchored to the reviewed lock and workflow."""
import json, os
from pathlib import Path

def expected_identity(lock, env):
    build = lock.get("internal_test_build")
    if type(build) is not int or build < 1:
        raise ValueError("reviewed internal build invalid")
    expected = ("0.24.38", str(build))
    if (env.get("HPE_RELEASE_VERSION"), env.get("HPE_RELEASE_BUILD")) != expected:
        raise ValueError("workflow release identity differs from reviewed lock")
    return expected

if __name__ == "__main__":
    lock = json.loads(Path(__file__).with_name("production-lock.json").read_text())
    actual = expected_identity(lock, os.environ)
    assert actual == ("0.24.38", str(lock["internal_test_build"])), actual
    for build in (None, str(lock["internal_test_build"] - 1), str(lock["internal_test_build"] + 1), "0" + actual[1]):
        try:
            expected_identity(lock, {"HPE_RELEASE_VERSION":"0.24.38","HPE_RELEASE_BUILD":build})
        except ValueError:
            pass
        else:
            raise AssertionError("incorrect build was accepted")
    for version in (None, "0.24.37", "0.24.39"):
        try:
            expected_identity(lock, {"HPE_RELEASE_VERSION":version,"HPE_RELEASE_BUILD":actual[1]})
        except ValueError:
            pass
        else:
            raise AssertionError("incorrect version was accepted")
    print("HPE_REVIEWED_RELEASE_IDENTITY_PREFLIGHT PASS", actual)
