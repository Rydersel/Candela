# Control displays from the command line

Open Candela and allow local commands and display information in **Settings →
Automation**. Use `candela capabilities --json` to see which controls the user
has enabled. Reading display information alone never grants write access.

## Find a display

Start with `list`, then replace `7` in the other commands with your display’s ID.

```sh
candela display list --json
candela display info 7 --json
candela display modes 7 --json
```

- **For scripts**, use the `panel-…` selector. It stays stable while Candela recognizes the monitor.
- **For a quick change**, use `primary`, `builtin` or the exact display name in quotes.
- **For identical displays**, use a numeric ID from a fresh list. IDs can change after reconnecting.

Check `availableActions` before making changes. `unavailableActions` explains missing permissions and hardware limits. HDR blocks audio and contrast. Automation also skips controls remapped to other monitor registers.

To change several displays at once, [apply a profile](profile-cli.md).

## Adjust a display

Replace `7` with your display target. In addition to display read access, enable the permission listed for each command.

| Command | Effect and permission |
| --- | --- |
| `candela display brightness 7 60` | Set brightness from 10 to 100 percent. Requires **Brightness**. |
| `candela display contrast 7 50` | Set external display contrast from 0 to 100 percent. Requires **Contrast**. |
| `candela display volume 7 25` | Set external display volume from 1 to 100 percent and unmute. Requires **Audio**. |
| `candela display mute 7 on` | Mute the monitor. Use `off` to unmute. Requires **Audio**. |
| `candela display hdr 7 on` | Enable HDR on an external display. Use `off` to disable it. Requires **Configuration**. |
| `candela display mode 7 42` | Preview mode 42 from `candela display modes 7`. Requires **Configuration**. |
| `candela display resolution 7 1920x1080 --hidpi --hz 60` | Preview a logical size, scale and rate. Requires **Configuration**. |

### Relative adjustments

Use whole percentages. A signed value like `-5` lowers the current level by five percentage points.

```sh
candela display brightness primary -5
```

- Steps of 1 to 100 stop at the slider limits. Candela refuses a downward step if brightness is already below 10%.
- Unmute before adjusting volume relatively. Setting an absolute level also unmutes.
- Check `prior` and `target` before retrying. Running the same step twice applies it twice.

## Choose a resolution

```sh
candela display resolution primary 1920x1080 --hidpi --hz 60 --dry-run
```

With display read access, `--dry-run` shows which mode matches and whether it would change the picture. Omit it to request a preview.

Specify the logical desktop size. If several modes match, add `--hidpi` or `--lodpi` and `--hz`, or choose an ID from `candela display modes primary`.

## Interpreting results

If you get `preview_requested`, someone at the Mac must check the picture and click **Keep** before the countdown ends. A verified preview still needs confirmation. Let it expire to revert.

Use Candela’s interface to enter or leave a rendered size. Automation can’t interrupt a pending rendered preview on another display.

Match `preview.id` against `display info` and check `preview.state`.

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

### Verify a control change

For brightness, contrast, volume and mute, check `verification` in the JSON reply.

- `ddc_register` means the monitor reported the expected register value.
- `native` means macOS confirmed the brightness value.
- `software_only` means Candela used software dimming.
- `unavailable` means Candela couldn’t confirm the value, as on a write-only monitor.

**Check the monitor before retrying a `readback_mismatch` error.** The change may already have reached it.

<details>
<summary>Why slider and monitor values can differ</summary>

The CLI uses Candela’s slider percentages. Brightness curves, monitor limits or software dimming can map 96% to a hardware value of 92. Changes made on the monitor itself may also take time to appear in `list` or `info`.

For hardware and native verification, `readback` includes `current` and `maximum` in device units. DDC readings also include the numeric register. These readings can’t measure actual light output.

</details>
