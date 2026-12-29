# Diagnostics

Open **Settings**, select a display and choose **Diagnostics**. Start with the summary at the top. Use the display switcher to compare monitors.

## What it shows

| Section | What to check |
| --- | --- |
| **Availability** | Why brightness, volume, contrast, mute or HDR is unavailable. |
| **Brightness Control** | Whether Candela uses native controls, monitor commands, software dimming or a combination. |
| **Right Now** | HDR, mirroring, Safe Mode, media keys, sound output, the last brightness command and any resolution problem. |
| **This Display** | Monitor identity, connection, current mode and available resolutions. |
| **Reported Capabilities** | Which commands an external monitor advertises and whether it reports values back. |

**Unanswered** means the monitor didn’t reply. It may still support the control. A **write-only** monitor accepts changes but returns zeros, so Candela tracks the last value it sent.

## Resume media keys

If you see **Media keys are paused**, check the reason in Keyboard or Diagnostics. Restore Accessibility access in System Settings if needed. Unlock your Mac and choose **Try Again**.

## Investigate a resolution change

If a preview reverts or the picture looks wrong, check **Last resolution problem** before quitting Candela. Compare the requested size and refresh rate with what macOS reported. The row includes the last recheck, how the preview ended and any failed signal timing check.

If macOS finishes switching late, a successful recheck starts a fresh countdown. Choose **Keep** only if the picture looks right. The earlier problem stays visible until you quit.

## Exporting the report

Reproduce the problem first. If the display is missing from the sidebar, you can still export a report from **Settings → About → Support**. Each export takes a fresh snapshot of **all connected displays** without sending test commands or changing settings.

- **Copy Report** puts plain text on the clipboard.
- **Save Report…** writes the report to a file you choose.
- **Prepare Hardware Report…** copies the report and opens a separate form for sharing monitor compatibility. For a problem with Candela, use [Report a bug](report-a-bug.md).

**Before sharing**, check custom display and audio device names for personal information. Candela redacts serial fields, known serials, storage keys and unrecognized capability data. Exporting a report uploads nothing.

<details>
<summary>What the report includes</summary>

- **System.** App and macOS versions, Mac model, permissions, Safe Mode, media keys, audio output and display count. Candela offers controls for the first 32 online displays.
- **Display setup.** Connections, modes and known reasons for missing hardware control. Some hubs and DisplayLink connections lack a DDC channel. Cached information can lag a reconnect.
- **Capabilities.** Monitor replies, advertised commands and whether Candela could read them. Capability text over 16,384 bytes is withheld.
- **Controls and context.** Current app values, hardware readings, reported limits, OLED care, mirroring, resolution problems and recent display events.

An accepted command alone can’t confirm that a screen got brighter or a speaker changed volume.

</details>
