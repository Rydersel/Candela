# Display profiles

Use **Profiles** above the brightness sliders to save a setup like “Desk” or
“Evening”. Pick which settings to remember for each display. For example,
lower brightness on both external monitors and volume on just one.
Existing brightness profiles keep working as saved.

## Save your first profile

1. Adjust your displays in Candela.
2. Open **Profiles** and enter a name. If you already have a profile, choose
   **Save Current Settings…** first.
3. Under **Include displays**, select your screens. Brightness (10–100%)
   is selected by default. Choose **Customize what’s saved** to change which
   controls to save on each screen. Supported displays also offer contrast
   (0–100%), volume (1–100%), display mode and HDR. If a level is missing, choose
   **Read levels** to check the selected monitors without changing them.
4. Choose **Save Profile**. Saving leaves your displays unchanged.

If a display disconnects while you’re editing, Candela keeps your choices.
Reconnect it to save its current values, or choose **Remove from profile**
to finish with the other displays.

**Display mode** saves the current [resolution](resolutions.md), scale and
refresh rate together. For example, you can save a 120 Hz mode for gaming
and a 60 Hz mode for work. You can include brightness, contrast and volume
alongside the mode or save just the mode. Stop mirroring or leave a
rendered size first. If the saved combination is missing or ambiguous
after reconnecting, Candela won’t substitute a different mode.

To save HDR, choose it on its own for that display. Switching HDR can
change which controls the display supports. Other displays in the same
profile can still use sliders. Profiles leave mute alone. Volume is available
only with monitor reads enabled and a level above zero. Candela checks
mute when the monitor advertises or uses a separate mute control. Some
monitors can hide their mute state while reporting a positive volume.

Open **Settings → Profiles** to see your displays and saved profiles
together. **Profiles → Manage Profiles…** in the menu bar opens the same page.
Choose **…** beside a saved profile to edit its name or shortcut, or to
delete it. Deleting a profile releases its shortcut and leaves your
displays as they are.

## Assign a keyboard shortcut

Choose **Record Shortcut** beside the profile name when saving, or open
**Settings → Profiles → … → Edit Name and Shortcut…** for a saved profile.
Press a key combination, then save. To remove it, clear the recorder and
save again. Cancel leaves the original assignment in place.

The shortcut works across apps while Candela is running. It follows the
profile if you rename it. It uses the same review and confirmation steps as
the menu bar, including a local preview for resolution changes.

## Switch and undo

Open **Profiles** and choose a name. The checkmark means the included controls
match the saved values. Extra displays are ignored. **Custom** means there is
no current match. A change made with a monitor's own buttons may take time to
show up in Candela.

If a display is disconnected or Candela cannot safely restore its previous
setting, review the details before continuing. You can cancel or apply the
available changes. Reconnecting a skipped display later does nothing. If
Candela cannot tell two displays apart, it stops before making any changes.

Candela previews each display mode that needs to change before applying
the other settings. Check the picture and choose **Keep** on this Mac.
Choose **Revert** or let the countdown expire to restore the previous mode.
Only use a profile that changes modes when someone can check the picture
on this Mac. A mode you already kept can remain in effect if you stop later.

Changes run one control at a time. A failure stops further changes. An
unverified result means Candela could not confirm the monitor's response.
Software dimming changes how the image looks without adjusting the backlight.

After switching in Candela, reopen the menu and choose **Undo** to restore
the previous settings. Restoring a display mode also requires a local
preview. Undo skips changes it cannot verify or safely restore,
including settings you adjusted afterward. The next profile application or
quitting Candela clears this history.

Profiles leave Keep Awake and [saved positions and rotations](display-setups.md)
alone. They stay on this Mac. Resetting Candela's settings removes them.

## From the command line

Enable **Allow local commands** and **Read display information** in [Automation](automation.md).
Use the name saved in Candela, quoting names that contain spaces.

```sh
candela profile list
candela profile info "Evening"
candela --json profile apply "Evening" --dry-run
```

The dry run checks the current display modes and Candela’s cached slider
and HDR values without changing them. Check `complete`,
`missingPermissions`, `requiresLocalConfirmation`, any `blocker` and the
entries in `displays`. The list command counts distinct displays. Other
commands return one row per saved `control` on each display. Slider values
are percentages. HDR uses 1 for on and 0 for off. For `mode`, `target` and
`current` describe the logical size (`width`, `height`), framebuffer
(`pixelWidth`, `pixelHeight`), `hiDPI` and `refreshHz`.

Applying requires permission for every saved control. The grant names match
`candela capabilities`. Brightness and contrast each have their own grant.
Volume uses `audio`. HDR and display modes share `configuration`. Open Candela
to review an incomplete plan or proceed with only the available changes.

When `complete` is true, run `candela --json profile apply "Evening"`.
If `requiresLocalConfirmation` is true, wait until someone is at the Mac
before running that command.

If the result is `preview_requested`, Candela requested a preview for
one display and left all other settings alone. Check the picture on the
Mac and choose **Keep**. Use the returned `displayID` and `preview.id` to
[check the outcome](display-cli.md#interpreting-results). After a confirmed
change, run the dry run again. Explicitly apply again to preview the next
mode or finish applying the remaining settings. Never loop over previews.

Candela checks the hardware where supported. A failure can leave earlier
changes in place. Check each control’s result before trying again.
Command-line changes persist and have no menu Undo.
