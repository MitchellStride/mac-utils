# PulseRelay

A Mac menu bar companion for the ChatGPT desktop app. Keep the official SidePulse app in charge of the Dot, including brightness, USB, storage mode and the current animation profile. Leave PulseBar closed to avoid two apps writing to one device.

## Start

1. On Apple Silicon with macOS 13 or newer and Xcode Command Line Tools, run `zsh build.sh PulseRelay` in the repository root. Copy `build/PulseRelay.app` to Applications and open it. This build is ad hoc signed.
2. Open **Privacy & Security → Accessibility** in System Settings. Add PulseRelay from Applications with **+** if needed and enable it. macOS grants broad Accessibility permissions. Only enable a build you trust. Replacing a locally signed app may require removing and adding it again.
3. Run the official `/Applications/SidePulse.app` with the default local service and leave the official Codex hooks enabled. PulseRelay tries to start SidePulse at launch when its service is absent.
4. Open the menu bar icon to see status, test amber, pause, or opt into **Open at login**. Closing the window leaves monitoring on. Quitting or pausing clears only PulseRelay's own status.

## What the light means

PulseRelay combines visible indicators into one status. SidePulse combines that with its other sessions. The colors below assume the Purple Focus profile.

| Signal | SidePulse state | Light |
| --- | --- | --- |
| A visible request or approval | Blocked with question kind | Fast amber |
| Working indicator or stop control | Working | Slow purple |
| New Ready indicator or return to the idle composer | Done for eight seconds | Green fade |
| No activity | Clear this companion's report | Cyan when all sources are idle |

For background chats, show ChatGPT's **Activity** view with **⌘⌥U** and include Chat and Work. A chat can be offscreen, collapsed or missing an accessible status. A question written only in a message has no separate signal. Detection depends on the English labels the desktop app exposes and can change with an app update. This does not cover chats that are only open in a browser or on another device.

## Privacy and troubleshooting

The reader targets the ChatGPT Mac app. It matches control labels in memory and keeps only status flags and counts. It does not use message text, screenshots, the clipboard, browser storage, network requests or UI actions. No conversation text or ID is sent to SidePulse. The official Codex integration manages its own event log separately.

PulseRelay uses the [SidePulse report command](https://github.com/inteliwear/sidepulse/blob/main/docs/protocol/program-status.md) with a fixed scope of `chatgpt-mac`. **SidePulse connected** means the service accepted the report. It cannot confirm the physical LED. The eight-second **Test amber** command exercises only the output path. When it ends, normal tracking resumes.

If the app cannot see controls, open the ChatGPT desktop window, verify the permission and check the menu again. If the Dot stays purple after PulseRelay is idle, check for other working sessions in SidePulse. The companion never clears another session. If the companion is force-quit, reopen it to resynchronize. To uninstall, quit, remove the login item and Accessibility grant, then move the app to Trash.

Run `zsh PulseRelay/test.sh` to exercise the classifier, priority rules, expiration and command arguments with synthetic inputs. No hardware or permissions are required for these checks.
