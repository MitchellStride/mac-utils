# PulseBar for Windows

This optional PowerShell companion runs locally on a Windows PC with a USB-connected Dot. It works independently of the Mac app. It expects a drive named `PulseDot` or `SidePulseDot` with storage mode on.

Keep `PulseBar.ps1` in a trusted local folder. In Windows PowerShell 5.1, open that folder, plug in the Dot and run the ten-second demo.

```powershell
.\PulseBar.ps1
```

To follow local Codex turns, run `.\PulseBar.ps1 -Action Install`. Restart Codex and review the PulseBar commands in `/hooks` before trusting them. The script needs permission to run under the PC's existing PowerShell policy. It does not change that policy.

| Signal | Event |
| --- | --- |
| Cyan roll | Prompt submitted or tool finished |
| Amber pulse | Permission requested |
| Pure green (`#00FF00`) fading to dark | Turn ended |
| Off | Turn interrupted |

Use `.\PulseBar.ps1 -Action Off` to stop a pattern. For a dimmer preview, try `.\PulseBar.ps1 -Action Demo -Brightness 15`. Hooks use 35% brightness. They discard input, make no approval decisions and skip an absent device. The most recent event wins across sessions. Active tools can interrupt a manual pattern.

Installation merges hooks into `hooks.json` and adds a marked block to the active global `AGENTS.md` or `AGENTS.override.md` in `CODEX_HOME` (normally `%USERPROFILE%\.codex`). Existing files get adjacent `.bak` copies when changed. Keep the script at its original path. Run `.\PulseBar.ps1 -Action Uninstall` before moving or deleting it, then restart Codex. This removes its commands and unmodified instruction block.

Windows hardware testing is pending. See the [Codex hooks reference](https://developers.openai.com/codex/hooks/) and [SidePulse LED format](https://github.com/inteliwear/sidepulse/blob/main/LEDS_FORMAT.md).
