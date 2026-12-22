# Troubleshooting

For a display problem, open **Settings**, select the monitor and choose **Diagnostics**. On an older version, choose **Settings → About → Check for Updates**.

## My resolution preview couldn’t be verified

If the picture looks wrong, let the preview revert. Before quitting Candela, check [Last resolution problem](diagnostics.md#investigate-a-resolution-change) for the size and refresh rate macOS reported.

If switching fails at a high refresh rate, try **60 Hz** first if both sizes support it. Then try the new size at 60 Hz. If that works, note which rate failed and whether the same size and rate work in **System Settings → Displays**.

## My brightness or volume keys stopped working

Unlock the Mac first. Candela 1.0.7 fixed an issue that could leave the keys disabled after sleep or screen lock.

In **Settings → Keyboard**, check for **Media keys are paused**. Restore Accessibility access in System Settings if needed, then click **Try Again**.

## Brightness works but the volume slider is greyed out

1. Check **System Settings → Sound → Output**. If you listen through the monitor, select it and confirm you can hear audio.
2. In Candela’s **Diagnostics**, check **Right Now → Sound output** and **Availability → Volume**. HDR can block volume control.
3. If the monitor doesn’t list a volume command, open its **Sound** section in Candela and set **Volume slider** to **Always enabled**. At low volume, try a small adjustment. If only the slider moves, return to **Enable automatically**.

For Kuycon P27U and P32U monitors, try **Enable automatically** first. Candela added support for these models in 1.0.5.

## My display won’t sleep

Check **Keep display awake** in the menu bar and **Settings → Automation → Active sessions**. A session marked **Mac only** lets the screen sleep. Other apps can still keep it awake.

If the screen stays on even with **Keep display awake** off, check the idle timeout in **System Settings → Lock Screen**. Candela 1.0.6 fixed an issue where listening for media keys could prevent display sleep.

## A display control is unavailable

Choose the display in Settings and open **Diagnostics → Availability**. Check the reason next to the control. Some monitors block contrast and audio controls while HDR is on.

## Static regions aren’t dimming

In **Settings → OLED Care**, select the enrolled display. Check both [measurement options](oled-care.md#measurement-and-the-heat-map) and Screen Recording access. Keep the pointer outside the background window and allow at least five minutes for a bright, still region to qualify.

Full-screen content, calls and other apps keeping the display awake can pause regional dimming.

## Terminal cannot find candela

In **Settings → Automation**, install **Command line**. If the command works by its full path, add `~/.local/bin` to your shell’s PATH.

```sh
~/.local/bin/candela doctor
```

## A command cannot keep the Mac awake

Keep Candela open and check **Allow local commands** and **Allow commands to keep the Mac awake**. Running with the lid closed requires [additional setup](automation.md#close-the-lid-during-a-job).

## Still stuck?

[Report a bug](report-a-bug.md) with the steps you took and, if possible, a diagnostics report.
