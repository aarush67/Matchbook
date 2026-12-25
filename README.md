<img src="docs/icon.png" width="96" alt="">

# Matchbook 

See how many Siri AI requests you have left, on your Mac and your iPhone.

Apple limits how many Siri AI and Apple Intelligence requests you can make each day, but doesn't show how many are left. Matchbook puts the number in your menu bar. Click it to see both devices, with a tile for each request you have left.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" width="452" alt="Matchbook's panel: 13 Siri requests left on the iPhone and 14 on the Mac, with rows for images, Shortcuts and apps.">
</picture>

## What it shows

- Siri AI requests left on this Mac, and when you get more
- Your other limits on this Mac, once you've used them: images, Shortcuts and apps that use Apple's cloud
- Siri AI requests left on your iPhone, by cable or Wi-Fi

It needs Apple's new daily limits, which are rolling out. If they aren't on for a device yet, Matchbook says so.

<img src="docs/welcome.png" alt="Three steps of the welcome window. Three big matches turn into one match for each request left on the Mac, then on the iPhone.">

The numbers and names in these pictures are made up.

## What you need

- macOS 27 or later, and an admin account
- For the iPhone's number: an iPhone that trusts your Mac. Connect it with a cable the first time. If it doesn't show up on Wi-Fi after that, turn on "Show this iPhone when on Wi-Fi" in Finder and click Apply.

## How it works

Your Mac and iPhone write their limits to their own logs. Matchbook asks them to refresh the numbers, then keeps only the lines about them. The iPhone's are read over the same connection Finder uses. Matchbook also asks the iPhone for its name and whether Wi-Fi is turned on for it.

The log hides which feature a limit belongs to. The biggest one is Siri AI. The others show up after you use them once, because macOS then writes which feature it fetched requests for. On the iPhone, only Siri AI is shown.

Matchbook only shows the limits. It can't change them or get around them. It uses no private frameworks and installs nothing on your Mac or iPhone.

Matchbook doesn't send your numbers to me or anyone else. The only thing it goes online for is new versions, from GitHub, and you can turn that off. See [Privacy](PRIVACY.md). If you turn on "Save to iCloud Drive", your numbers are saved as a text file in your own iCloud Drive.

## Good to know

- Apple doesn't document any of this, so an update to macOS or iOS can break it.
- Click refresh to get the latest numbers. Otherwise the iPhone's is read about every 15 minutes, and when you open Matchbook.
- Matchbook can't be on the Mac App Store, because apps there can't read the system log.

## Credits

Matchbook started from [pdfux's gist](https://gist.github.com/pdfux/824cf9d79ad17f9750116bf2f2a4be64), which worked out that macOS writes these limits to its log, and what the lines mean. Matchbook is a separate app with its own code, and pdfux isn't involved in it.

Updates work with [Sparkle](https://sparkle-project.org).

Matchbook isn't made by or connected with Apple. Siri and Apple Intelligence are trademarks of Apple Inc.

## License

[MIT](LICENSE). You can use, change and share the code, as long as you keep the license with it. If you publish your own version, please give it a different name and icon.
