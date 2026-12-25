#!/bin/zsh
# Makes the two files for a GitHub release from a notarized Matchbook.dmg, or from the app Xcode exported.
# ./release.sh ~/Desktop/Matchbook.dmg ~/Desktop/notes.md
set -e
input=${1:?Give Matchbook.dmg or the exported Matchbook.app} notes=${2:?Give a text file that says what is new}
input=${input:A} notes=${notes:A}
cd "${0:A:h}"
[[ -f $notes ]] || { echo "There's no file at $notes."; exit 1 }

if [[ $input == *.dmg ]]; then
  disk=$(mktemp -d)
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$disk" "$input"
  trap 'hdiutil detach -quiet "$disk"' EXIT
  app=$disk/Matchbook.app
else
  app=$input
fi
[[ -d $app ]] || { echo "Matchbook.app isn't in there."; exit 1 }
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
echo "Matchbook $version"
# The DMG's ticket covers the app inside it.
xcrun stapler validate -q "$input" && spctl -a "$app" || { echo "${input:t} isn't notarized. Notarize it first, see RELEASING.md."; exit 1 }

tool=$(ls -t ~/Library/Developer/Xcode/DerivedData/Matchbook-*/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast 2>/dev/null | head -1)
[[ -n $tool ]] || { echo "Open Matchbook in Xcode once, so it downloads Sparkle."; exit 1 }
out=build/release-$version
[[ -e $out ]] && { echo "$out is already there. Move it away first."; exit 1 }
mkdir -p "$out"
if [[ $input == *.dmg ]]; then cp "$input" "$out/Matchbook-$version.dmg"; else ditto -c -k --keepParent "$app" "$out/Matchbook-$version.zip"; fi
cp "$notes" "$out/Matchbook-$version.md"
"$tool" --account matchbook --embed-release-notes --download-url-prefix "https://github.com/aarush67/Matchbook/releases/download/v$version/" "$out"
rm "$out/Matchbook-$version.md"
echo "Make a GitHub release with the tag v$version, and add both files from $out:"
ls "$out"
