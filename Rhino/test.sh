#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
A=Packages/StrandAnalytics/Sources/StrandAnalytics
echo "import Foundation; extension Bundle { static var module: Bundle { .main } }" > "$T/Resource.swift"
swiftc -emit-module -emit-object -whole-module-optimization -module-name WhoopProtocol Packages/WhoopProtocol/Sources/WhoopProtocol/*.swift "$T/Resource.swift" -emit-module-path "$T/WhoopProtocol.swiftmodule" -o "$T/protocol.o"
swiftc -I "$T" "$T/protocol.o" "$A/HRVAnalyzer.swift" "$A/RhinoNight.swift" Rhino/main.swift -o "$T/test"
"$T/test"
