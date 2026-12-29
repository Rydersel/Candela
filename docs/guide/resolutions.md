# Resolutions

Open **Settings**, choose a display and look under **Display**. Start with **Size** for a larger or smaller desktop, or **Refresh rate** for smoother motion.

## The controls

- **Size** changes the logical desktop size and keeps the current refresh rate when available.
- **Refresh rate** changes the rate at the current size.
- **All Sizes & Refresh Rates** shows recommended sizes or the full list. Filter the full list by refresh rate.
- **Remember this resolution** saves the size and rate for reconnects. Choose **Forget** to clear it.

**Native** uses the panel’s own timing. **Scaled** renders a larger image and downsamples it. A **low resolution** option has a sharper alternative at the same desktop size.

## Confirm or revert

Check the picture before choosing **Keep**. Look for missing edges, black bars or stretched shapes.

**If the screen goes blank or you can’t reach the buttons, wait.** After 30 seconds Candela tries to restore the previous resolution. If you can see Settings, follow the countdown there to find the confirmation window.

## Favorites

In **All Sizes & Refresh Rates**, click the star beside a size. To save the current one, click the star beside **Size**. Favorites appear at the top of the menu bar list and in Settings. Click the filled star in Settings to remove one.

A favorite is a shortcut. Use **Remember this resolution** separately to restore a size on reconnect.

Favorites keep their size, rendering resolution and refresh rate. **Rendered by Candela** sizes use the display’s current rate. If a favorite is unavailable, Candela keeps it listed without substituting a different mode.

## The recommended size

When the monitor reports its physical dimensions, Candela may suggest a size that makes text easier to read. Choose **Use This Size** to preview it or **Dismiss** to keep your current settings.

## The sizes macOS does not list

**Added by Candela** marks additional HiDPI sizes Candela found for your display. Some combinations can crop the desktop or add black bars, so Candela filters out modes without a matching full-width signal at that rate.

Check [Diagnostics](diagnostics.md) for the number of withheld modes. See [Advanced settings](advanced-settings.md) for the timing guard.

## In-between sizes

Turn on **More sizes** for extra steps between the sizes your display reports. Options marked **Rendered by Candela** use a virtual display and may use more memory. Seeing that extra display in System Settings is expected.

The full list of modes reported by the monitor won’t include the active rendered size. Turning **More sizes** off first tries to restore the original mode. If that fails, the choices stay available for recovery.

## When a size fails

- **Change never started.** Check the message and finish any display operation already in progress.
- **Preview could not be verified.** Give the display a moment to settle. A successful recheck enables **Keep** with a new countdown. If the size or rate is still wrong, choose **Revert Now**. Try another refresh rate.
- **Preview could not be resolved.** The preview may still be active. If the automatic revert already ran, retry from the confirmation window.
- **Remembered size could not be restored.** Check which mode is active. Candela may have used a nearby size or left the display unchanged. Choose an available mode and save it again.

Before quitting Candela, [check the last resolution problem](diagnostics.md#investigate-a-resolution-change).

<details>
<summary>How Candela checks the display signal</summary>

When the display controller reports stable readings, Candela checks the signal size and refresh rate. A signal can be smaller than the desktop even when macOS reports success.

- **Added by Candela.** The signal must match the chosen rate and use the panel’s native resolution or the mode’s pixel size. On failure, Candela tries to restore the previous mode and hides the failed size on that connection until restart.
- **Rendered by Candela.** Candela checks the underlying display mode. On HDR displays it may toggle HDR once to renegotiate the link. If the signal remains wrong, Candela removes the active rendered size. You can select it again.

If the controller gives no reading, an unstable reading or a stale result from the previous mode, the usual preview countdown still applies. Diagnostics includes signal size and refresh rate when available.

</details>

## Safe Mode

Hold Shift while launching Candela to skip automatic restoration at startup and wake. This also pauses OLED care, monitor readbacks and writes on quit. Sliders and shortcuts still send commands. Relaunch normally to leave Safe Mode.
