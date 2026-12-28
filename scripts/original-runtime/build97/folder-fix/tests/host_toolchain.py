"""Compile host-only QA helpers without leaking iPhone cross-build settings.
Production Apple iOS target commands keep their own unchanged environment.
"""
from pathlib import Path
import os,platform,subprocess,sys

def native_environment(environ=None):
    env=dict(os.environ if environ is None else environ)
    # Apple clang consults IPHONEOS_DEPLOYMENT_TARGET even with no -target flag.
    # Also prevent externally supplied target flags, SDKs and cc overrides.
    keys={"SDKROOT","SDK_NAME","SDK_DIR","SDK_VERSION","ARCHS","VALID_ARCHS","ARCHFLAGS",
          "TARGET","TARGET_TRIPLE","HOST","CROSS_COMPILE","TOOLCHAINS","RC_ARCHS",
          "CC","CXX","CPP","LD","CFLAGS","CXXFLAGS","CPPFLAGS","LDFLAGS",
          "CCC_OVERRIDE_OPTIONS","CPATH","C_INCLUDE_PATH","CPLUS_INCLUDE_PATH",
          "LIBRARY_PATH","DYLD_LIBRARY_PATH","DYLD_FRAMEWORK_PATH",
          "SWIFTFLAGS","OTHER_CFLAGS","OTHER_SWIFT_FLAGS","OTHER_LDFLAGS"}
    for key in list(env):
        if key in keys or key.endswith("_DEPLOYMENT_TARGET"):
            del env[key]
    return env

def macos_settings(env):
    arch=platform.machine()
    if arch not in {"arm64","x86_64"}:
        raise RuntimeError("unsupported macOS QA host architecture: "+arch)
    # Match the running Python process, including a possible Rosetta host.
    target=arch+"-apple-macosx11.0"
    def query(*args):
        return subprocess.check_output(["/usr/bin/xcrun","--sdk","macosx",*args],
                                       env=env,text=True).strip()
    sdk=query("--show-sdk-path")
    if not Path(sdk).is_dir():
        raise RuntimeError("macOS SDK not found: "+sdk)
    return target,sdk,query

def c_library(source,dest):
    env=native_environment()
    if sys.platform=="darwin":
        target,sdk,query=macos_settings(env)
        cmd=[query("--find","clang"),"-target",target,"-isysroot",sdk,"-dynamiclib"]
        print("HPE_NATIVE_STORAGE_QA_TARGET",target,"SDK",sdk,flush=True)
    else:
        cmd=["cc","-shared","-fPIC"]
    subprocess.run([*cmd,"-std=c17","-Wall","-Wextra","-Werror","-DHPE_STORAGE_TEST",
                    str(source),"-o",str(dest)],env=env,check=True)

def recovery_test(source,test,temp):
    env=native_environment()
    target,sdk,query=macos_settings(env)
    tool=temp/"hpe-storage-recovery"
    print("HPE_NATIVE_SWIFT_QA_TARGET",target,"SDK",sdk,flush=True)
    subprocess.run([query("--find","swiftc"),"-target",target,"-sdk",sdk,"-parse-as-library",
                    str(source),str(test),"-o",str(tool)],env=env,check=True)
    subprocess.run([str(tool),str(temp/"hpe76-recovery-fixture")],env=env,check=True)

if __name__=="__main__":
    if len(sys.argv)!=4 or sys.platform!="darwin":
        raise SystemExit("usage on macOS: host_toolchain.py recovery-source.swift QA.swift temporary-directory")
    recovery_test(*[Path(x).resolve() for x in sys.argv[1:]])
