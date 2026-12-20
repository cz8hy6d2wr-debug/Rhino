set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 'https://github.com/gdorgian/aura/releases/download/v12.2.3/Aura-12.2.3-source.zip' -o "$tmp/base.zip"
echo "6420fd4c51fdca228b22e25fa9c6d367915ea0fc471d7a16875bd2f03523a7f0  $tmp/base.zip" | sha256sum -c -
unzip -q "$tmp/base.zip" -d "$tmp"
cp -a "$tmp/Aura-12.2.3-source/." .
git apply changes.patch
sed -i 's/Noop Aura/Rhino/g;s/Aura Rhino/Rhino/g;s|gdorgian/aura|cz8hy6d2wr-debug/Rhino|g;s/Aura-Rhino-unsigned/Rhino-unsigned/g' Strand/Resources/Localizable.xcstrings
icons=StrandiOS/Resources/Assets.xcassets
cp "$icons"/AppIcon-Mint.appiconset/*.png "$icons/AppIcon.appiconset/"
git add -f -- .gitignore Config LICENSE NOTICE Packages README.md Rhino START.md Strand StrandiOS StrandiOSShared StrandiOSWidgets TERMS.md Vendor project.yml
GIT_INDEX_FILE="$tmp/check" git read-tree "$(git write-tree)"
GIT_INDEX_FILE="$tmp/check" git rm -qr --cached --ignore-unmatch .github changes.patch import.sh
test "$(GIT_INDEX_FILE="$tmp/check" git write-tree)" = 1604ab7dfaab1c20f686ddfa8ca602d832b8b702
