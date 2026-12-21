# Everyday controls

## Adjust brightness across displays

Open the menu bar and drag the slider under a display’s name to adjust
its brightness. **All displays** shows the average for the included displays,
so it moves when you change one of them. Drag **All displays** to set them
to the same percentage.

To switch between different levels for each display, save a
[display profile](display-profiles.md). You can assign a keyboard shortcut
to each profile.

## Keep display awake

Click the label or chevron beside the switch in the **Keep display awake** row
to reveal the duration slider. During a timed hold that label shows when the
hold ends: the time alone for today, for example "Until 4:00 PM", then
"tomorrow", a weekday within the coming week, or a month and day further out.
The slider's stops are **15 minutes**, **30 minutes**, **1 hour**, **2 hours**,
**4 hours**, **8 hours**, and **Until turned off**. Choosing a stop starts the
hold for that long, and choosing another while it runs restarts it from now.
During a hold set with a custom end time that no stop matches, the duration
reads **Custom**. Turning on the switch starts the hold with the duration
shown. Turning the switch off ends it.

**Custom End Time…** opens the end-time window. Click the date to choose a day
from the calendar, then edit the hour and minute fields. The time controls use
your 12- or 24-hour clock preference. Choose a future end time within the next
year and click **Keep Awake**; **Cancel** leaves the current hold unchanged.

Candela releases its display-sleep assertion when the timer ends, including after
the Mac wakes from sleep. Quitting also ends the hold. It is never saved across
app launches. Keep Awake also stops idle, blackout, unfocused and regional
dimming from starting while the hold is active; lock dimming still applies.

## Keep the Mac awake with the lid closed

On a MacBook, expand **Keep display awake** and turn on **Keep awake with lid
closed**. On first use, Candela explains why it needs a background helper.
Click **Set Up Helper** and follow the guide in System Settings to turn on Candela
under background app activity. macOS may ask for an administrator password.
When you start from the menu bar, Keep Awake starts after approval and
Candela shows the end time. Choose **Not Now** to leave sleep unchanged.
Setting up the helper for [automated jobs](automation.md) is separate and
doesn’t start a timer.

The main switch, duration slider, and **Custom End Time…** apply to the whole
session. Turning on the lid-closed switch starts Keep Awake if it was off.
It keeps an existing deadline, or starts a timer for the duration shown.
If the duration is **Until turned off**, lid-closed mode uses one hour.
Turning off the modifier allows lid-close sleep again and keeps the display hold
running. Turning off the main switch ends both.

The helper restores normal sleep when the last lid-closed hold ends.
A manual timer runs to its deadline even if you quit Candela.
If another app or command has already disabled sleep, Candela leaves that
override in place.

## Pause OLED dimming

Click an enrolled display's care status below its name, then choose **Pause Dimming for
15 Minutes**, **Pause Dimming for 1 Hour**, or **Pause Dimming Until…**. The
custom picker applies only when you click **Pause Dimming**. **Cancel** leaves
the current pause unchanged, and **Resume Now** ends it early. The same choices
are on the display's OLED Care page under **Dimming**.

A pause removes existing dimming and pauses idle, blackout, lock, unfocused and
regional dimming on that display. Panel hours and active measurements continue.
macOS can still sleep the display.
The pause follows that display through reconnects and counts time asleep.
Quitting Candela, resetting its settings or turning off that display's
enrollment ends it. Resuming starts a fresh idle period rather than immediately
applying an old idle timeout.

## Optional HDR shortcut

Open **Settings → Keyboard**, find **Toggle HDR** under **More**, and assign a
shortcut. It is unassigned by default and does not change the brightness or
volume key modes. Put the pointer on the external display you want to change
before pressing it. A brief message identifies the result or explains why HDR
could not change.

The shortcut does not choose another monitor when the pointer is on the built-in
screen or an unsupported target. During a Checkup or another display change,
such as a resolution preview, it asks you to finish that first; during a
settings reset or another HDR change, it asks you to wait for that to finish.
The panel HDR button follows the same coordination rules. Turn off a size
marked **Rendered by Candela** before enabling HDR. Unsupported displays and an
HDR transition that the display does not confirm receive explanatory feedback.
