# PulseBar for Windows

Leave the Dot in **Work Mode** when you move it from the Mac to your PC. With no drive letter, the PowerShell companion uses Windows' WinUSB interface to control both LEDs. It reads the active and saved storage settings, checks the Dot identity and waits for the firmware to acknowledge each program. The only USB write it sends is a live LED program. Switch storage modes on the Mac.

## First connection

1. On your Mac, switch on Work Mode and wait for **Direct USB**. Connect just that Dot to your PC. Close any other apps controlling the LEDs.
2. Keep `PulseBar.ps1` and `WinUsbDot.cs` together in a trusted local folder. Use Windows PowerShell 5.1 or PowerShell 7 in that folder. The script uses the existing Windows execution policy and compiles the included WinUSB helper with Add-Type.
3. Run the read-only check, then play the ten-second demo.

```powershell
.\PulseBar.ps1 -Action Status
.\PulseBar.ps1 -Action Demo -Transport USB -Brightness 66
```

Look for **Transport = WinUSB**, **WorkMode = True**, and **StorageActive = False** and **StorageSaved = False**. A successful demo reports the device's applied counter. Run Status again to read it back. If you see **Drive**, storage is enabled. The default Auto mode uses a verified mounted PulseDot or SidePulseDot volume when available. Use `-Transport USB` to require direct control or `-Transport Drive` to require a drive.

## If Windows cannot connect

- **No device** — reconnect the Dot directly and check Device Manager for USB hardware ID `VID_1A86&PID_FE10`.
- **Driver or open error** — the Dot needs a working WinUSB interface in Work Mode. Windows' automatic binding depends on the device descriptors and installed drivers. Check the matching device's driver and close any competing controllers. If Windows sees an unknown device, check with SidePulse for a compatible driver. Leave the USB storage driver intact.
- **Pending or uncertain result** — reconnect and run Status. The script never retries an uncertain write through another interface.
- **Script or Add-Type blocked** — use an environment that permits the script and WinUSB helper. PulseBar does not install drivers or change security settings.

See [Microsoft's WinUSB documentation](https://learn.microsoft.com/windows-hardware/drivers/usbcon/winusb-installation) and [SidePulse USB storage](https://github.com/inteliwear/sidepulse#usb-storage-on-sidepulse-dot). Check the first transfer on your PC. Offline tests cannot verify its driver binding.

## Optional Codex hooks

After the demo works, run `.\PulseBar.ps1 -Action Install`. Restart local Codex and review the PulseBar commands in `/hooks` before trusting them. Already installed at this path? Replace the script and add the C# file alongside it. Existing hooks automatically select the right transport.

| Signal | Event |
| --- | --- |
| Cyan roll | Prompt submitted or tool finished |
| Amber pulse | Permission requested |
| Pure green (`#00FF00`) fading to dark | Turn ended |
| Off | Turn interrupted |

Use `.\PulseBar.ps1 -Action Off` to stop a pattern. Hooks use 35% brightness, discard their input, make no approval decisions and skip an absent device. The most recent event wins across sessions. Active tools can interrupt a manual pattern.

Installation merges hooks into `hooks.json` and adds a marked block to the active global `AGENTS.md` or `AGENTS.override.md` in `CODEX_HOME` (normally `%USERPROFILE%\.codex`). Changed files get adjacent backup copies. Run `.\PulseBar.ps1 -Action Uninstall` before moving or deleting the companion, then restart Codex. This removes its commands and unmodified instruction block.

Run `.\Test-PulseBar.ps1` for offline tests with simulated USB responses and a temporary file. [Codex hooks reference](https://developers.openai.com/codex/hooks/) · [SidePulse LED format](https://github.com/inteliwear/sidepulse/blob/main/LEDS_FORMAT.md)
