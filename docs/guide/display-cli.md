# Control displays from the command line

Open Candela and allow local commands and display information in **Settings →
Automation**. Use `candela capabilities --json` to see which controls the user
has enabled. Reading display information alone never grants write access.

To switch several controls or displays together, use a [saved display profile](display-profiles.md#from-the-command-line).
Profiles preview changes to resolution and refresh rate one display at a
time. Each changed display needs local confirmation before you continue.

```sh
candela display list --json
candela display info 7 --json
candela display modes 7 --json
```

Replace `7` with a current display ID, `builtin`, `primary`, the exact
display name in quotes, or the `panel-…` selector from `list`. Use the selector
in scripts. It stays the same while Candela recognizes the same panel identity.
If two displays share a name or identity, choose a numeric ID from a fresh
list. IDs can change after reconnecting a display. Commands target one display
and never fall back to another.

Values in `list` and `info` come from Candela's controllers. These can differ from physical settings after
a change made on the monitor itself. Check each display’s `availableActions`
before issuing commands. `unavailableActions` explains what prevents each
other control from working, including missing permissions or active HDR.
Audio and contrast values are omitted while HDR blocks those controls.

Percentages use the same scale as Candela’s sliders. Brightness curves,
hardware limits and software dimming can change the value sent to the monitor.
For example, a brightness setting of 96% can map to 92 on a monitor’s
0–100 scale. Candela verifies the mapped value when reading back the register.

| Command | Additional permission | Effect |
| --- | --- | --- |
| `display brightness 7 60` | Brightness | Set brightness from 10 to 100 percent. |
| `display contrast 7 50` | Contrast | Set external display contrast from 0 to 100 percent. |
| `display volume 7 25` | Audio | Set external display volume from 1 to 100 percent and unmute. |
| `display mute 7 on` | Audio | Mute the monitor. Use `off` to unmute. |
| `display hdr 7 on` | Configuration | Enable HDR on an external display. Use `off` to disable it. |
| `display mode 7 42` | Configuration | Request a preview of mode 42 from `display modes 7`. |
| `display resolution 7 1920x1080 --hidpi --hz 60` | Configuration | Request a preview by logical size, scale and rate. |

Prefix each command with `candela`. Percentages must be whole numbers.
A signed number changes brightness, volume or contrast by that many
percentage points. For example, `candela display brightness primary -5`
lowers brightness by five points. Relative steps of 1 to 100 stop at the
control’s limits. If brightness is already below 10%, Candela refuses a
downward step to avoid raising it. Unmute before adjusting volume by a
relative amount, or set an absolute volume to unmute at that level.
The response shows the previous slider value (`prior`) and
the new value (`target`). Check the current value before retrying a relative
change. Running the same relative command twice applies the step twice.

Display controls use the same hardware paths as the app. Audio and contrast
are unavailable while HDR is active. A control that has been remapped to
other monitor registers is unavailable through automation.

## Choose a resolution

```sh
candela display resolution primary 1920x1080 --hidpi --hz 60 --dry-run
```

Use `--dry-run` with display read access to see the matched mode and whether
it would change the picture. Omit `--dry-run` to request a preview. The size
is the logical desktop size. You can omit the scale (`--hidpi` or `--lodpi`)
and refresh rate (`--hz`) when only one mode matches. Candela refuses ambiguous
requests and suggests mode IDs. Check `candela display modes primary` for
the complete list.

## Interpreting results

A mode request that returns `preview_requested` requires a person to click
**Keep** in Candela before the timer ends. Leaving the preview unanswered
lets it revert. Match the `preview.id` in the response against `display info`
to follow the latest preview on that display. A verified preview still needs
confirmation. Use the app to select or leave a rendered size. Automation
cannot change a display using a rendered size or interrupt a pending
rendered size preview on another display.

The `preview.state` field reports progress.

| State | What to do |
| --- | --- |
| `requested` | Wait for the queued preview. |
| `verified` | Check the picture locally and decide whether to keep it. |
| `transitioning` | The live mode has changed or is unreadable. Check again after it settles. |
| `kept` | A person confirmed the change. |
| `reverted` | The previous mode was restored. |
| `refused` or `failed` | Read `reason` and check [display diagnostics](diagnostics.md#investigate-a-resolution-change). |

A delayed change may still pass a later check while the timer is running.
If a new request replaces the ID, the earlier outcome is unknown.

For brightness, contrast, volume, and mute, check `verification` in the JSON
response. `ddc_register` means the monitor reported the expected register
value. `native` means macOS reported matching brightness. For either result,
`readback` contains `current` and `maximum` in the device’s units. DDC readings
also include the numeric register. Neither measures light output. `software_only` means Candela used software dimming.
`unavailable` means Candela could not verify the setting, for example when a
monitor accepts writes but does not answer reads. A conflicting read returns
a `readback_mismatch` error. A write may already have reached the display
when an error is reported. Check the display before retrying.
