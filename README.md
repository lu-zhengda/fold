# Fold

Fold is a free, open-source clipboard manager for Mac that lets you find and reuse earlier copies while keeping your history encrypted on your Mac.

![Fold’s shelf with a masked password, a color, a link and an order number ready to paste into Notes](docs/paste-stack/shelf-with-stack-light.png)

## Install Fold

**[Download the latest release](https://github.com/lu-zhengda/fold/releases/latest)** for macOS 26 or 27. Open the .dmg file, drag Fold into Applications, then open it from there.

Or install with Homebrew.

```sh
brew install --cask lu-zhengda/tap/fold
```

If Homebrew asks you to trust the cask, run `brew trust --cask lu-zhengda/tap/fold` and repeat the install command.

## Get back something you copied

Copy a few items, then press **Control–Option–V** or click Fold in the menu bar. Type to search, use the arrow keys to select a clip and press **Return**. If the button says **Copy**, press **Command–V** where you want to paste.

- **Find a screenshot by the words in it.** Fold recognizes text on your Mac. You can also search by app, name or type.
- **Find a clip when you forget the exact words.** Turn on Search by Meaning in Settings → Capture. This experimental English-only feature is off by default. It skips private clips and runs entirely on your Mac. Your clips and searches never leave it.
- **Keep private clips masked.** Unlock them with Touch ID or your Mac password. Fold saves confidential copies by default, including marked password-manager items. Detection can miss secrets. Pause capture to keep a copy out entirely.
- **Save what you reuse.** Put addresses in Favorites or collect links on a pinboard.
- **Paste several items in order.** Queue them in Paste Stack, or set a Paste Previous shortcut to get back the item you just replaced.
- **Choose what to paste.** Press **Command–K** to remove tracking parameters from a link, copy text from an image or format JSON. The original stays in history.

[Read the user guide](docs/GUIDE.md) for shortcuts, storage limits and private clip settings.

## FAQ

**Will it run on my Mac?** Fold supports macOS 26 (Tahoe) and 27 on Apple silicon and Intel Macs that run those versions.

**What permissions does it need?** Allow clipboard reading when prompted. Accessibility is optional and lets Auto Paste send Command–V for you.

**Where does my data go?** Clipboard contents stay on your Mac. Fold encrypts saved history and keeps the key in your login Keychain. Other apps with clipboard access can read a private clip once you copy it again.

**How do I update?** Open Settings → General to check for updates or turn on automatic updates. Update checks contact GitHub. With Homebrew, run `brew upgrade --cask --greedy lu-zhengda/tap/fold`.

## Help improve Fold

[Share feedback](https://github.com/lu-zhengda/fold/issues/new?template=feedback.yml) · [Report a bug](https://github.com/lu-zhengda/fold/issues/new?template=bug.yml) · [Request a feature](https://github.com/lu-zhengda/fold/issues/new?template=feature.yml)

[Release notes](https://github.com/lu-zhengda/fold/releases) · [Contributing](docs/CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT license](LICENSE)
