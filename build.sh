#!/bin/zsh
set -euo pipefail

projectDir="${0:A:h}"
# A release build may set REMINDME_UPDATE_FEED and REMINDME_UPDATE_PUBLIC_KEY.
# The default public key belongs to the RemindMe-release account in the signing Mac's Keychain.
sparkleDir="${REMINDME_SPARKLE_DIR:-$projectDir/Vendor/Sparkle}"
distDir="${REMINDME_DIST_DIR:-$projectDir/dist}"
appName="提醒一下.app"
mkdir -p "$distDir"
workDir="$(mktemp -d "${TMPDIR:-/tmp}/remindme-build.XXXXXXXX")"
stageDir="$(mktemp -d "$distDir/.remindme-stage.XXXXXXXX")"
bundle="$stageDir/$appName"
cleanup() {
  # Restore the last signed build if publishing was interrupted.
  if [[ ! -d "$distDir/$appName" && -d "$stageDir/previous.app" ]]; then
    mv "$stageDir/previous.app" "$distDir/$appName"
  fi
  rm -rf "$workDir" "$stageDir"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$bundle/Contents/Frameworks" "$workDir/modules"
/usr/bin/python3 "$projectDir/scripts/configure-update.py" "$projectDir/Info.plist" "$bundle/Contents/Info.plist"
/usr/bin/codesign --verify --deep --strict "$sparkleDir/Sparkle.framework"
/usr/bin/ditto --noextattr --noqtn "$sparkleDir/Sparkle.framework" "$bundle/Contents/Frameworks/Sparkle.framework"
cp "$sparkleDir/LICENSE" "$bundle/Contents/Resources/Sparkle-LICENSE.txt"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
swiftInclude="/Library/Developer/CommandLineTools/usr/include/swift"
swiftFlags=()
if [[ -f "$swiftInclude/module.modulemap" && -f "$swiftInclude/bridging.modulemap" ]] &&
   /usr/bin/grep -q 'module SwiftBridging' "$swiftInclude/module.modulemap" &&
   /usr/bin/grep -q 'module SwiftBridging' "$swiftInclude/bridging.modulemap"; then
  # Some CLT installs include an obsolete duplicate definition of SwiftBridging.
  touch "$workDir/empty.modulemap"
  /usr/bin/python3 - "$swiftInclude/module.modulemap" "$workDir" <<'PY'
import json
from pathlib import Path
import sys
old, cache = sys.argv[1], Path(sys.argv[2])
overlay = {"version": 0, "roots": [{"type": "file", "name": old,
                                    "external-contents": str(cache / "empty.modulemap")}]}
(cache / "overlay.json").write_text(json.dumps(overlay))
PY
  swiftFlags=(-vfsoverlay "$workDir/overlay.json" -Xcc -ivfsoverlay -Xcc "$workDir/overlay.json")
fi

mkdir -p "$workDir/Sources"
cp "$projectDir"/Mellow/*.swift "$workDir/Sources/"
xcrun swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macosx14.0" -sdk "$sdk" \
  -module-cache-path "$workDir/modules" "${swiftFlags[@]}" \
  -F "$sparkleDir" -framework Sparkle -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  "$workDir"/Sources/*.swift -o "$bundle/Contents/MacOS/RemindMe"
helper="$bundle/Contents/Library/LoginItems/RemindMeLogin.app"
mkdir -p "$helper/Contents/MacOS"
xcrun swiftc -O -target "$(uname -m)-apple-macosx14.0" -sdk "$sdk" \
  -module-cache-path "$workDir/modules" "${swiftFlags[@]}" \
  "$projectDir/LoginHelper/main.swift" -o "$helper/Contents/MacOS/LoginHelper"
cp "$projectDir/LoginHelper/Info.plist" "$helper/Contents/"
/usr/bin/codesign --force --sign - "$helper"
cp "$projectDir"/Resources/* "$bundle/Contents/Resources/"
/usr/bin/plutil -lint "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --deep --strict "$bundle"

if [[ -d "$distDir/$appName" ]]; then
  mv "$distDir/$appName" "$stageDir/previous.app"
fi
mv "$bundle" "$distDir/$appName"
print -r -- "$distDir/$appName"
