# PulseBar

A two-dot menu bar controller for [SidePulse Dot](https://sidepulse.io/). It runs locally on Apple Silicon Macs with macOS 13 or later. No driver, account or network connection is required for the lights.

![Simulation of both LEDs during Northern Lights](../docs/images/northern-lights.svg)

## First run

1. From the root of mac-utils run `zsh build.sh`. Move `build/PulseBar.app` to Applications or your own Applications folder before opening it.
2. Plug in the Dot. Allow PulseBar access to removable volumes if macOS asks. The popover should show the firmware version.
3. Click **Northern Lights** for an 18-second sweep through blue, violet, gold and mint. The three buttons underneath preview the status patterns for eight seconds each. The previous mode resumes automatically.
4. Choose **Connect Codex**. Review the changes, then start a fresh local Codex session. Open `/hooks` in Codex and review the PulseBar commands before trusting them. Automatic hooks are skipped until trusted. The app can still receive manual signals.
5. Choose **Open at Login** if you want the app to run after signing in. Keep **Follow Codex** enabled. **Lights Off** pauses automatic updates until you turn them back on.

## Work Mode

**Work Mode** switches a compatible SidePulse Dot between its normal USB drive and direct USB LED control. This setting is saved on the Dot and follows it between devices. It only changes the storage interface. USB hardware and software policies still apply. Use it on a managed computer only with permission.

1. On your Mac, close any files on the Dot and connect only one Dot. Switch **Work Mode** on and confirm. PulseBar requests a normal eject of the matching disk, then asks the Dot to save the setting and reconnect. An eject failure stops the change.
2. Leave it plugged in while PulseBar verifies the same serial and the active and stored settings. The first time you switch modes, macOS may treat the Dot as a new USB accessory. If you recognize it, approve that connection on the unlocked Mac. **Direct USB** means there is no mounted drive. Codex, brightness and previews use the USB LED interface.
3. For a Windows PC with WinUSB, leave **Work Mode** on and use the [Windows companion](Windows/README.md). Before using iPhone lights or another file-based controller, turn **Work Mode** off on a Mac that allows removable storage. Confirm **Restore Drive** and wait for the drive to return.

If verification times out during a macOS accessory prompt, dismiss the alert, finish the connection and use the refresh arrow. PulseBar also checks for USB arrivals every three seconds. If the mode is unavailable, check that only one Dot is connected and check firmware support. If the response is uncertain, reconnect the Dot and check the displayed mode before retrying. PulseBar never rewrites the startup pattern or installs firmware. See [Apple's accessory guide](https://support.apple.com/en-us/102282), the vendor's [Dot storage documentation](https://github.com/inteliwear/sidepulse#usb-storage-on-sidepulse-dot) and [firmware notes](https://github.com/inteliwear/sidepulse/blob/main/firmware/README.md).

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

- In drive mode the app looks for a mounted PulseDot or SidePulseDot volume with the expected status fields. It writes patterns to the existing `LEDS.LED`. Eject any mounted volume in Finder before moving the Dot between devices.
- Use the refresh arrow after granting removable volume access. Avoid running multiple LED controllers at once. USB storage must stay enabled for file control.
- Run `zsh PulseBar/test.sh` to check program sizes, a simulated volume, state priorities, the Codex merge and simulated USB transfers including busy disks, failed writes and lost acknowledgements. Add `--detect` for a read-only hardware check.

## Other devices

- For Windows, use the independent [PowerShell companion](Windows/README.md). It supports a normal mounted drive and direct WinUSB control in Work Mode.
- On a USB-C iPhone with iOS 27 or later, use the [SidePulse Dot app](https://apps.apple.com/us/app/sidepulse-dot/id6783052325) for patterns and Apple Shortcuts. For remote push from a computer, the [vendor's CLI and pairing flow](https://sidepulse.io/setup) are separate from PulseBar. Background updates depend on iOS.

[LED format](https://github.com/inteliwear/sidepulse/blob/main/LEDS_FORMAT.md) · [Codex hooks](https://developers.openai.com/codex/hooks/) · [Global instructions](https://developers.openai.com/codex/guides/agents-md/)
