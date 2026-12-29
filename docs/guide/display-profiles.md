# Display profiles

Open **Profiles** above the brightness sliders to save a setup like “Desk” or “Evening”. You can lower brightness on both monitors and change volume on just one.

## Save your first profile

1. Adjust your displays, then open **Profiles**. If you already have a profile, choose **Save Current Settings…**.
2. Enter a name and select the screens under **Include displays**.
3. Brightness is selected by default. Choose **Customize what’s saved** to pick controls per screen. If a value is missing, **Read levels** checks the monitors without changing them.
4. Choose **Save Profile**. If a display disconnected, reconnect it or choose **Remove from profile** to finish without it.

To rename or delete a profile, open **Settings → Profiles** and choose **…** beside its name. Deleting a profile releases its shortcut and leaves display settings unchanged.

## Which settings can I save?

- **Brightness and contrast** use the slider percentages. Brightness starts at 10%, contrast at 0%.
- **Volume** requires monitor reads and a level above zero. Profiles leave mute unchanged. Some monitors report a positive level even while muted.
- **Display mode** saves [resolution](resolutions.md), scale and refresh rate together. Stop mirroring or leave a rendered size first. Candela won’t substitute another mode if it can’t find an exact match.
- **HDR** must be the only setting saved for that display because switching HDR can change which controls work. You can still save sliders for other displays.

## Assign a keyboard shortcut

Choose **Record Shortcut** when saving, or open **Settings → Profiles → … → Edit Name and Shortcut…**. Press a key combination and save. Clear the recorder and save to remove it.

Shortcuts work across apps while Candela is running. Renaming a profile keeps its shortcut.

## Switch and undo

Open **Profiles** and choose a name. A checkmark means the included controls match the profile. **Custom** means no profile matches. Changes made with the monitor’s own buttons can take time to appear.

If a display is unavailable, review the changes and cancel or apply what’s available. Skipped displays won’t change on reconnect. If Candela can’t tell two displays apart, it stops before changing either.

**Stay at the Mac for display mode changes.** Check each preview and choose **Keep** or **Revert**. Letting the countdown expire also reverts the current preview. Previously confirmed changes can remain if you stop or a later step fails.

Choose **Undo** in the menu to restore the previous settings. Undo skips controls you adjusted afterward or Candela can’t safely restore. Restoring a mode requires another preview. Applying another profile or quitting clears Undo.

Profiles are local to this Mac. They leave Keep Awake and [saved layouts](display-setups.md) alone. Resetting Candela removes them.

## From the command line

Use [`candela profile`](profile-cli.md) to switch saved profiles from Terminal, a script or an AI agent. Check the changes with `--dry-run` first. CLI changes persist after the job ends and have no menu Undo.
