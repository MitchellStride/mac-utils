# PulseBar

A two-dot menu bar controller for [SidePulse Dot](https://sidepulse.io/). It runs locally on Apple Silicon Macs with macOS 13 or later. No driver, account or network connection is required for the lights.

![Simulation of both LEDs during Northern Lights](../docs/images/northern-lights.svg)

## First run

1. From the root of mac-utils run `zsh build.sh`. Move `build/PulseBar.app` to Applications or your own Applications folder before opening it.
2. Plug in the Dot with USB storage enabled. Allow PulseBar access to removable volumes if macOS asks. The popover should show the firmware version.
3. Click **Northern Lights** for an 18-second sweep through blue, violet, gold and mint. The three buttons underneath preview the status patterns for eight seconds each. The previous mode resumes automatically.
4. Choose **Connect Codex**. Review the changes, then start a fresh local Codex session. Open `/hooks` in Codex and review the PulseBar commands before trusting them. Automatic hooks are skipped until trusted. The app can still receive manual signals.
5. Choose **Open at Login** if you want the app to run after signing in. Keep **Follow Codex** enabled. **Lights Off** pauses automatic updates until you turn them back on.

## Reading the lights

| Light | Meaning | Events |
| --- | --- | --- |
| Cyan rolling over dark blue | Working | UserPromptSubmit or resuming after approval |
| Amber pulse | Needs input | PermissionRequest or manual waiting signal |
| Pure green (`#00FF00`) fading to dark | Turn ended | Stop |
| Dark | Idle or paused | Interrupt, SessionEnd or expiration |

Green means the turn ended. It cannot verify whether a build passed. With multiple active sessions, waiting takes priority over working, then finished. Finished lasts eight seconds. Working and waiting expire after an hour without a fresh signal. Brightness starts at 35%. A preview temporarily takes precedence over automation.

## Integration and privacy

**Connect Codex** adds a marked block to the active global `AGENTS.md` (or a nonempty `AGENTS.override.md`) and merges six command hooks into `hooks.json` under the app's `CODEX_HOME`, normally `~/.codex`. It leaves `config.toml`, notifications and hook trust alone. Changed nonempty files get adjacent backup copies. Disconnect before moving or deleting the app. Use a fresh session after changes.

The hook decodes the event name and session ID from standard input and replies with an empty JSON object. It makes no approval decisions. A private temporary directory holds a hashed session key, timestamp, event type and light state. No prompt text, tool output or chat history is saved. The menu app must be running to drive the Dot. The global guidance gives Codex a fallback for unconfirmed hooks. A sandbox can restrict these signals.

For scripts, replace the application path if needed.

```sh
"$HOME/Applications/PulseBar.app/Contents/MacOS/PulseBar" --signal working
"$HOME/Applications/PulseBar.app/Contents/MacOS/PulseBar" --signal waiting
"$HOME/Applications/PulseBar.app/Contents/MacOS/PulseBar" --signal done
"$HOME/Applications/PulseBar.app/Contents/MacOS/PulseBar" --signal off
```

## Device and troubleshooting

- The app looks for the first mounted PulseDot or SidePulseDot volume with the expected status fields. It writes only to the existing `LEDS.LED`. It never changes the startup program or firmware. Eject the volume in Finder before moving the Dot between devices.
- Use the refresh arrow after granting removable volume access. Avoid running multiple LED controllers at once. USB storage must stay enabled for file control.
- Run `zsh PulseBar/test.sh` to check the program sizes, simulated volume, state priorities and Codex merge with temporary fixtures. Add `--detect` for a read-only hardware check.

## Other devices

- For Windows, use the independent [PowerShell companion](Windows/README.md). Its integration runs on that PC.
- On a USB-C iPhone with iOS 27 or later, use the [SidePulse Dot app](https://apps.apple.com/us/app/sidepulse-dot/id6783052325) for patterns and Apple Shortcuts. For remote push from a computer, the [vendor's CLI and pairing flow](https://sidepulse.io/setup) are separate from PulseBar. Background updates depend on iOS.

[LED format](https://github.com/inteliwear/sidepulse/blob/main/LEDS_FORMAT.md) · [Codex hooks](https://developers.openai.com/codex/hooks/) · [Global instructions](https://developers.openai.com/codex/guides/agents-md/)
