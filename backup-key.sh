#!/bin/zsh
# Saves a copy of the key that signs updates to the Desktop. Put it somewhere private, then delete it from there.
set -e
tool=$(ls -t ~/Library/Developer/Xcode/DerivedData/Matchbook-*/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys 2>/dev/null | head -1)
[[ -n $tool ]] || { echo "Open Matchbook in Xcode once, so it downloads Sparkle."; exit 1 }
file=~/Desktop/matchbook-key.txt
[[ -e $file ]] && { echo "$file is already there."; exit 1 }
umask 077
"$tool" --account matchbook -x "$file"
[[ -s $file ]] && echo "Saved to $file"
