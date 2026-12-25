# Releasing

1. In Xcode, raise **Version** and **Build** for the Matchbook target. Build has to go up every time, or nobody gets the update.
2. **Product > Archive**, then **Distribute App > Direct Distribution**. When Apple is done, export the app.
3. Make a DMG from the exported app, signed and notarized too.
4. Write what's new in a text file, one line for each thing, starting with `- `.
5. Run `./release.sh path/to/Matchbook.dmg notes.md`. It also takes the app itself, and makes a zip then.
6. Make a GitHub release with the tag it prints, like `v1.1`, and add the DMG and `appcast.xml`. Don't mark it as a pre-release, because Matchbook looks at the latest full release.

The key that signs updates is in the Keychain of the Mac that made it, under the account `matchbook`. It never belongs in this folder.
