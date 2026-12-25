# Privacy

Last updated December 25, 2026

I don't collect anything. Matchbook has no account, no analytics and no server, so nothing you do in it reaches me.

## What it reads

- **On your Mac:** the lines about Siri AI and Apple Intelligence limits in the system log. They have numbers in them, not what you asked Siri.
- **On your iPhone, if you pick one:** the same kind of lines. The iPhone sends its log to your Mac over the cable or your Wi-Fi, and Matchbook keeps only the lines about limits and drops the rest right away. To find iPhones, it also asks the ones that trust your Mac for their name and whether Wi-Fi is turned on for them.

To talk to your iPhone, Matchbook uses the pairing your Mac made when you tapped Trust. It keeps those keys in memory while it needs them and never saves or sends them.

## What it saves

On your Mac: your settings, which iPhone you picked, the last number it read from it, and when it last checked for updates.

If you turn on "Save to iCloud Drive", it also saves a small text file with your numbers and your iPhone's name in your own iCloud Drive. It's off unless you turn it on.

If you turn on "Show in Droppy", Matchbook gives your numbers to its droplet in the Droppy app on the same Mac when it asks. It doesn't send your iPhone's name. It's off unless you turn it on.

## What goes over the internet

About once a day, Matchbook asks GitHub if there's a new version, and downloads it from there if you say yes. It sends no details about you or your Mac beyond what any download does, like your IP address and the version of Matchbook you have. [GitHub's privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement) covers that part. You can turn this off with "Check for updates by itself" in the settings.

That's the only time Matchbook connects to the internet itself. When it refreshes your numbers, it asks macOS and iOS to check your limits, and they get them from Apple as they normally do. If you turn on iCloud Drive, Apple syncs that file for you.

## Removing it

Quit Matchbook and delete the app. If you turned on "Save to iCloud Drive", delete the Matchbook folder there too. To also remove its settings, run this in Terminal:

```
defaults delete com.sangeetha.Matchbook
```

## Questions

Open an issue on GitHub. Issues are public, so leave out anything private.
