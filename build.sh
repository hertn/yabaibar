#!/bin/zsh
# Build YabaiBar.app (universal: Intel + Apple Silicon) into ~/Applications. Runs the selftest first.
# Bundles yabai from Homebrew (brew install asmvik/formulae/yabai on the build Mac only).
set -e
cd "${0:A:h}"
[ -f icon.icns ] || { cat make-icon.swift Mark.swift | swift - && iconutil -c icns icon.iconset -o icon.icns && rm -rf icon.iconset; }
src=(Updater.swift main.swift Model.swift SettingsView.swift PanesSetup.swift PanesMore.swift ProfilesView.swift Mark.swift Checks.swift)
t=$(mktemp -d)
swiftc -O -target $(uname -m)-apple-macos12.0 $src -o $t/selftest 2>&1 | grep -v warning: || true
$t/selftest --selftest
yabai=$(readlink -f "$(command -v yabai)") # universal, signed by its author
app=~/Applications/YabaiBar.app
tmp=$t/YabaiBar.app
mkdir -p "$tmp/Contents/MacOS" "$tmp/Contents/Resources"
cp Info.plist "$tmp/Contents/"
cp "$yabai" icon.icns yabai-LICENSE.txt "$tmp/Contents/Resources/"
for arch in x86_64 arm64; do swiftc -O -target $arch-apple-macos12.0 $src -o $t/YabaiBar-$arch; done
lipo -create $t/YabaiBar-x86_64 $t/YabaiBar-arm64 -output "$tmp/Contents/MacOS/YabaiBar"
chmod -R u+w "$tmp"; xattr -cr "$tmp"
# known by bundle id, not this build's hash: the Accessibility permission survives rebuilds
codesign -s - --force -r='designated => identifier "com.hertn.yabaibar"' "$tmp"
rm -rf "$app"; mv "$tmp" "$app"
echo "built $app"
if [ "$1" = release ]; then
  # the zip the in-app updater downloads; upload it AND the dmg to the GitHub release named v<version>
  v=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
  mkdir -p dist; rm -f dist/YabaiBar-$v.zip
  ditto -c -k --keepParent "$app" dist/YabaiBar-$v.zip
  echo "release dist/YabaiBar-$v.zip"
  # the drag-to-Applications disk image people download the first time (opens a Finder window for a few seconds)
  ./make-dmg.sh "$app" dist/YabaiBar-$v.dmg dmg-background.tiff
fi
