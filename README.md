# mac-utils

Lightweight menu bar apps for Apple Silicon Macs running macOS 13 or later. Both are built with Swift and AppKit.

## Function Keys

Switch between standard **F1–F12** keys and **brightness, volume, and media controls**. The menu bar shows **F1** or **Fn** to reflect the current mode. For a script-only toggle, run `zsh toggle-function-keys.sh`.

## PixelShift

Click the diagonal arrows in the menu bar and pick a desktop size for your Mac’s main display.

| Preset | Desktop size | Use |
| --- | --- | --- |
| Default | 1408 × 881 | Everyday reading and browsing |
| More Space | 2408 × 1506 | Fit RuneLite and a video side by side |

The menu shows the current resolution and checks the active preset. A dimmed preset means macOS does not offer that exact logical size on the main display. PixelShift checks when you open the menu and applies a change only when you select a preset.

To install, unzip **PixelShift-Apple-Silicon.zip**, move **PixelShift.app** to **Applications**, and open it once. On first launch it registers to open automatically when you log in. Use **Open at Login** in the menu to change that setting. If macOS needs approval, **Approve Open at Login…** opens the relevant settings.

## Build

With Xcode Command Line Tools installed, run:

```sh
zsh build.sh
```

The `build/` folder contains both apps and a separate ZIP for each. Builds are ad-hoc signed. GitHub Actions also builds both apps on pull requests and pushes to `main`.

[Releases](https://github.com/MitchellStride/mac-utils/releases)
