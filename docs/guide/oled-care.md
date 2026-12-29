# OLED care

Open **Settings → OLED Care** to set up dimming and measurement for each screen. Open **Health** to review panel hours, exposure and checkups together.

## Enrolling a display

Choose an external display and turn on **Enroll this display in OLED care**. By default, Candela dims to 50% after five idle minutes, dims while locked and counts hours of use.

You can change each setting. Candela only dims or measures enrolled displays.

## Dimming

Under **Dimming**, choose when Candela should darken this screen. Your saved brightness stays the same.

- **Idle dim** starts after a period without keyboard or mouse activity anywhere on the Mac. Playback, calls and other activity that keeps the screen awake can delay it.
- **Dim while the screen is locked** uses the idle brightness. A key or click lifts it temporarily without unlocking the Mac.
- **Turn the screen black after longer** blacks out the screen after a longer idle period. Click to wake it without activating anything. A key press also wakes it but reaches the active app.
- **Dim while this display has nothing in focus** darkens an unused display. Click into it to restore brightness.

### Pause dimming temporarily

Choose **Pause Dimming** for 15 minutes, an hour or until a time you choose. **Resume Now** ends the pause. Measurements and panel hours continue. You can also [pause from the menu bar](everyday-controls.md#pause-oled-dimming).

### Automatic static-region dimming

This optional setting dims bright areas that stay still in background windows. Turn on both [measurement options](oled-care.md#measurement-and-the-heat-map) and grant Screen Recording access first.

Your foreground app and the window under the pointer stay clear. Full-screen content, apps keeping the display awake and Candela’s own foreground windows suspend this protection.

**Leave regional dimming off when judging colour or brightness.** A paused video or photo can look static to the detector.

<details>
<summary>How adaptive regional protection decides</summary>

Candela looks for six matching samples across at least five minutes. A bright region must sit inside a single stationary window. A change in content or window ownership restarts the check.

Eligible regions normally dim by 15%. After 30 exposure readings, regions with above-average exposure can dim by up to 25%. Edges taper to soften visible boundaries.

After the pointer leaves a window, it stays clear for two seconds, then eligible regions fade back over one second.

Sleep, a display change, a failed capture, a gap over 90 seconds or disabling measurement resets these checks. Your cumulative exposure history stays intact.

Candela retains coarse brightness values and regional fingerprints. It can miss motion between readings and overlays macOS excludes from capture.

</details>

## Screen chrome

**Screen Chrome** lets you automatically hide the menu bar and Dock to reduce static content. These settings affect the whole Mac.

## Measurement and the heat map

Select an enrolled display and open **Measurement**. You can enable either option independently. Both pause on battery at 20% charge or less.

- **Measure how bright each part of this display is** is off by default and requires Screen Recording. Once a minute during use, Candela reduces the image to a 24 × 10 brightness grid. It discards the screenshot.
- **Note which apps are on this display** is on by default and needs no permission. Candela records window positions and app names. Window titles and contents stay private.

Choose **Open Heat Map** in Health or open it from the display’s OLED Care page. The map reflects exposure since measurement began. It can’t measure physical wear or account for earlier use.

| Status | What it means |
| --- | --- |
| Measured | Brightness is relative to this display’s average. |
| Not enough readings yet | The map needs at least 30 readings before showing figures. |
| Estimated | Brightness measurement is off. App activity can show where windows spent time, but there’s no brightness map. |

If macOS revokes Screen Recording access, the window shows a warning. Existing readings stay on your Mac.

## Panel hours

**Count hours of use** counts time while macOS reports the display awake and unmirrored. The total survives disconnects. If you switch off a monitor with its power button, macOS may still count it as awake.

## The provenance record

Under **Health**, choose **… → Export provenance…** to save one display’s hours, exposure history and checkups together. Choose **Copy summary** for a shorter record.

**Check a provenance file** compares a file with its saved hash. The data is self-reported and can’t certify the panel’s condition. Candela uploads nothing.

## Write-only displays

OLED care works even when a monitor accepts commands but reports zeros. For these displays the brightness slider shows the last value Candela sent. Check [Diagnostics](diagnostics.md) to see whether your monitor supports readback.

## Safe Mode

Hold Shift while opening Candela to pause dimming, measurements and hours for one session. Existing history stays intact.
