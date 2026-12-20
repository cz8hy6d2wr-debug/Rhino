#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for t in xcodegen xcodebuild swiftc ditto; do
  command -v "$t" >/dev/null || { echo "Fehlt: $t. Siehe START.md"; exit 1; }
done
bash Rhino/test.sh
xcodegen generate
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
xcodebuild -project Strand.xcodeproj -scheme NOOPiOS -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$build/Derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$build/Derived/Build/Products/Release-iphoneos/Rhino.app"
test -f "$app/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" = de.rhino.auralab.noop
mkdir -p "$app/ThirdParty"
for dep in "$build"/Derived/SourcePackages/checkouts/*; do
  for f in "$dep"/LICENSE* "$dep"/COPYING* "$dep"/NOTICE*; do
    if [ -f "$f" ]; then cp "$f" "$app/ThirdParty/$(basename "$dep")-$(basename "$f")"; fi
  done
done
mkdir -p "$build/Archive/Payload"
ditto "$app" "$build/Archive/Payload/Rhino.app"
out="$PWD/Rhino-unsigned-$(date +%Y%m%d-%H%M%S).ipa"
ditto -c -k --norsrc "$build/Archive" "$out"
echo "$out"
