# Checkup

Open **Settings → Health** (⌘5) and choose **Run a checkup**. Checkup helps you spot dead pixels, burn-in and uneven lighting, and tests the modes and controls a monitor advertises.

## Before the run

Choose a new monitor, a used purchase or a recheck, then select the display. Review the planned tests and maximum duration. You can stop at any time. Candela saves the partial report.

## What it runs

- **Identity and controls.** Candela reads the monitor’s identity and checks whether brightness, contrast and volume respond over DDC.
- **Resolution and refresh rate.** Candela tries the native mode and each advertised refresh rate.
- **Witness card.** Check that the circle looks round, the square looks square and the edges are visible.
- **Colour fields.** Look for defects on solid colours, greys and a gradient. Each field lasts at most 20 seconds, or 10 for white. You can view each up to three times.
- **HDR.** Candela checks reported support and whether the display completes an HDR switch.

If the monitor refuses a test, Checkup records the reason and continues.

## How claims are graded

Read each result separately. Checkup doesn’t give an overall pass or certify the panel.

| Result | Meaning |
| --- | --- |
| Observed | Candela saw the requested change. |
| Refused | The display rejected the request. |
| Not observed | Candela couldn’t verify the result. For example, HDR can block a hardware reading. |
| Self-reported | The monitor supplied this information. |
| Inconclusive | The visual check couldn’t establish how small a defect you could see. |

## The planted control

Checkup deliberately adds a small mark to one field. Tap it when you see it. This checks what you can spot from your seat.

If you miss the mark, Checkup tries a larger one. Missing the 8-pixel mark makes the colour fields **inconclusive**. Other results stand.

## The report

In **Health → Past checkups**, choose a display under **Show checkups for**. Choose **Show details** to read a report or **Show all** to see more than the latest three.

Use **…** to copy a summary, delete a run or export a `.candela-checkup.json` file. **Verify a report** checks that its contents match its saved hash. The visual results reflect what the person running the test saw.

Reports stay on this Mac in `~/Library/Application Support/Candela/Checkups/`. To include hours and exposure history, [export a provenance record](oled-care.md#the-provenance-record).
