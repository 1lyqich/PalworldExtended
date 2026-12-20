#!/bin/bash
set -e
MSVC="C:/Program Files/Microsoft Visual Studio/2022/Community/VC/Tools/MSVC/14.44.35207"
SDK="C:/Program Files (x86)/Windows Kits/10"
SDKV="10.0.26100.0"
export INCLUDE="$MSVC/include;$SDK/Include/$SDKV/ucrt;$SDK/Include/$SDKV/um;$SDK/Include/$SDKV/shared"
export LIB="$MSVC/lib/x64;$SDK/Lib/$SDKV/ucrt/x64;$SDK/Lib/$SDKV/um/x64"
export MSYS2_ARG_CONV_EXCL="*"
cd "C:/tmp/pwe_setup"
python - <<'PY'
import json
cfg = json.load(open(r"C:/PalworldMods/PWE_repo/repo.json", encoding="utf-8"))
base = "https://raw.githubusercontent.com/%s/%s/%s/" % (cfg["owner"], cfg["name"], cfg["branch"])
open(r"C:/tmp/pwe_setup/repo_config.h", "w", encoding="utf-8").write('#define PWE_DEFAULT_REPO L"%s"\n' % base)
print("repo_config.h:", base)
PY
"$SDK/bin/$SDKV/x64/rc.exe" -nologo -fo setup.res setup.rc
"$MSVC/bin/Hostx64/x64/cl.exe" -nologo -O2 -MD -EHsc -std:c++17 -utf-8 -DUNICODE -D_UNICODE -DNDEBUG -c -Fo:miniz.obj miniz.c
"$MSVC/bin/Hostx64/x64/cl.exe" -nologo -O2 -MD -EHsc -std:c++17 -utf-8 -DUNICODE -D_UNICODE -DNDEBUG -Fe:PWE_Setup.exe -Fo:setup.obj setup.cpp miniz.obj setup.res /link /SUBSYSTEM:WINDOWS
"$SDK/bin/$SDKV/x64/signtool.exe" sign /sha1 DF2302A5CC3B01AF8FB778FED613A02D2EC483F5 /fd sha256 /tr http://timestamp.digicert.com /td sha256 /d "Palworld Extended Setup" PWE_Setup.exe >/dev/null && echo SIGNED
echo BUILD_OK
