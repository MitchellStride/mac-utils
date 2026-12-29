# SidePulse Dot

To match the current lights, import **SidePulse-Idle-Off.json** in SidePulse’s animation profile settings and select **Purple Focus (Idle Off)**. The profile includes all three custom animations. For the original pulsing idle light, import **SidePulse-Purple-Focus.json** instead.

| Agent state | Light |
| --- | --- |
| Working, running tools or making progress | Slow purple pulse |
| Waiting for input or blocked by an error | Fast amber blink |
| Completed | Green for six seconds, then fade out |
| Ready and idle | Off in the current profile |

## Full settings on another Mac

The profile alone changes the lights. The full settings also include daily dark hours from 9 PM to 9 AM, including alerts.

1. Install [SidePulse](https://sidepulse.io/setup) and quit its menu bar app.
2. Run `sidepulse service stop` and back up `~/.config/sidepulse/agent-monitor/`.
3. Copy `settings.json` and the entire `animations/` folder into that directory. This replaces existing preferences. Device IDs and USB paths are omitted so the new Mac can discover its device.
4. Run `sidepulse service start` and reopen the menu bar app.

For computers without profile import, the individual files in `animations/` contain standalone LED programs. See the [device guide](https://sidepulse.io/setup) for direct playback.
