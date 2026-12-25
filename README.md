# mac-utils

Four lightweight menu bar apps for Apple Silicon Macs running macOS 13 or later, built with Swift and AppKit.

Playing RuneLite on a MacBook Neo? Switch to F-key shortcuts and fit a video beside the game, then switch back to media controls and your everyday resolution when you’re done.

<img src="docs/images/menu-bar.png" width="314" alt="Mac menu bar with arrows pointing to PixelShift and the Fn indicator for Function Keys">

## <img src="docs/images/function-keys.png" width="32" height="32" align="center" alt=""> Function Keys

Click **Fn** or **F1** to switch the top row between brightness and volume controls and standard **F1–F12** keys. For the same toggle in a script, run `zsh toggle-function-keys.sh`.

## <img src="docs/images/pixelshift.png" width="32" height="32" align="center" alt=""> PixelShift

Click the diagonal arrows to switch your main display between **Default (1408 × 881)** and **More Space (2408 × 1506)**. A checkmark shows the active size. Unavailable sizes are dimmed.

## <img src="docs/images/pulsebar.png" width="32" height="32" align="center" alt=""> PulseBar

Follow local Codex tasks on a SidePulse Dot. Cyan means working, amber means input needed, and green marks the end of a turn. Adjust brightness, play the **Northern Lights** demo or turn on **Work Mode** for direct USB control with storage disabled. [Setup and controls](PulseBar/README.md) · [Windows companion](PulseBar/Windows/README.md)

## PulseRelay

Use the official SidePulse app and its own light profiles while tracking visible activity in the ChatGPT desktop app. PulseRelay checks for question, approval and running controls using read-only Accessibility calls. It works alongside the official Codex hooks. Leave PulseBar closed while SidePulse controls the Dot. [Setup, privacy and limitations](PulseRelay/README.md)

## Install or build

Unzip the app, move it to **Applications**, and open it. PixelShift enables **Open at Login** on first launch. You can change it from the menu or approve it in System Settings if prompted.

With Xcode Command Line Tools installed, run `zsh build.sh` to create all four apps and their ad-hoc signed ZIPs in `build/`.

[Releases](https://github.com/MitchellStride/mac-utils/releases)
