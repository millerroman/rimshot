<p align="center"><img src="assets/icon.png" width="160" alt="Rimshot icon"></p>

<h1 align="center">Rimshot</h1>

<p align="center"><b>Hit the rim of your trackpad.</b><br>
Swipe the edges for brightness and volume, tap the corners for play and mute.</p>

<p align="center"><a href="README.md">Українська</a></p>

A tiny macOS menu bar app that turns the edges and corners of your trackpad into controls:

| Gesture | Action |
|---|---|
| Swipe up/down along the **left edge** | Screen brightness |
| Swipe up/down along the **right edge** | Volume |
| Tap the **top-left corner** | Play / Pause |
| Tap the **top-right corner** | Mute / Unmute |

Two Swift files, no dependencies. One universal app for Apple Silicon and Intel Macs.

> **Beta.** Tested on a MacBook Air (Apple Silicon) with macOS 26. Intel Macs and older
> macOS versions build fine but are not tested yet — please report in [Issues](../../issues).

## Requirements

- macOS 11 Big Sur or newer
- A built-in MacBook trackpad or a Magic Trackpad (can be connected after launch)
- Brightness control works on the built-in display only

## Install

1. Download `Rimshot-x.y.z.zip` from [Releases](../../releases) and unzip it.
2. Move `Rimshot.app` to `/Applications`.
3. Open it. If macOS says the app can't be verified, open
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
   (Only needed for builds that are not notarized.)
4. When asked, enable Rimshot in
   **System Settings → Privacy & Security → Accessibility**.
5. Quit Rimshot from the menu bar icon and open it again — the permission
   only takes effect after a restart.

To start it at login: **System Settings → General → Login Items → +**.

## Build from source

Needs Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh
open Rimshot.app
```

`build.sh` builds a universal binary (arm64 + x86_64), puts it in
`Rimshot.app` and packs `Rimshot-<version>.zip`.

Tip for development: unsigned (ad-hoc) builds lose the Accessibility permission
after every rebuild. Create a self-signed code signing certificate named
**Rimshot Local Signing** in your login keychain (Keychain Access → Certificate
Assistant → Create a Certificate, type *Code Signing*) and `build.sh` will use it
automatically, so the permission survives rebuilds.

```bash
VERSION=0.2.0 ./build.sh                                      # set the version
SIGN_ID="Developer ID Application: Name (TEAMID)" ./build.sh  # sign with your certificate
```

Run the tests (gesture recognition, brightness smoothing, device filtering; no Xcode needed):

```bash
./test.sh
```

## Settings

Tweak the values in `enum Config` at the top of `Sources/Core.swift` and rebuild:
edge zone width, corner size, volume step, brightness smoothing, tap timing.
Brightness speed can also be picked from the menu bar icon: **Швидкість яскравості** (brightness speed).

## Known limitations

- Rimshot reads raw trackpad touches through Apple's private
  `MultitouchSupport` framework and sets brightness through the private
  `DisplayServices` framework. A future macOS update may break them.
- Magic Mouse is ignored: its surface is touch-sensitive too, but gestures are for trackpads only.
- A physical click in a top corner also counts as a tap.
- Builds that are not signed with a Developer ID lose the Accessibility
  permission after every update: remove Rimshot from the list and add it again.

## Icon

The icon is drawn in code. To change it, edit `assets/make_icon.swift`, then:

```bash
swift assets/make_icon.swift assets/icon.png
```

and rebuild `assets/Rimshot.icns` from it with `sips` and `iconutil`.

## License

[MIT](LICENSE)
