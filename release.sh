#!/bin/zsh
# Makes the two files for a GitHub release from the notarized app Xcode exported.
# ./release.sh ~/Desktop/Matchbook.app notes.md
set -e
app=${1:?Give the exported Matchbook.app} notes=${2:?Give a text file that says what is new}
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
xcrun stapler validate -q "$app" || { echo "This app isn't notarized. Export it with Distribute App > Direct Distribution."; exit 1 }
tool=$(ls -t ~/Library/Developer/Xcode/DerivedData/Matchbook-*/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast 2>/dev/null | head -1)
[[ -n $tool ]] || { echo "Open Matchbook in Xcode once, so it downloads Sparkle."; exit 1 }
out=build/release-$version
[[ -e $out ]] && { echo "$out is already there. Move it away first."; exit 1 }
mkdir -p "$out"
ditto -c -k --keepParent "$app" "$out/Matchbook-$version.zip"
cp "$notes" "$out/Matchbook-$version.md"
"$tool" --account matchbook --embed-release-notes --download-url-prefix "https://github.com/aarush67/Matchbook/releases/download/v$version/" "$out"
rm "$out/Matchbook-$version.md"
echo "Make a GitHub release with the tag v$version, and add both files from $out:"
ls "$out"
