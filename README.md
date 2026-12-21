<p align="center">
  <img src=".github/assets/icon.png" width="128" height="128" alt="Candela app icon">
</p>

<h1 align="center">Candela</h1>

<p align="center">
  <b>Look after your displays, from the menu bar or the command line.</b><br>
  Track panel health, reduce OLED burn-in risk and check for defects.<br>
  Control brightness, volume and HiDPI scaling on external monitors. Free and open source for Mac.
</p>

<p align="center">
  <a href="https://candela.fyi/download?placement=readme"><img src=".github/assets/download-macos.png" height="45" alt="Download Candela for macOS"></a>
  &nbsp;
  <a href="#install"><img src=".github/assets/install-homebrew.png" height="45" alt="Install with Homebrew"></a>
  &nbsp;
  <a href="https://candela.fyi"><img src=".github/assets/visit-site.png" height="45" alt="Visit candela.fyi"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-e8a13a" alt="macOS 14 or later">
  <img src="https://img.shields.io/github/downloads/Rydersel/Candela/total?label=downloads" alt="Downloads">
  <img src="https://img.shields.io/badge/signed%20%26%20notarized-Apple-e8a13a" alt="Signed and notarized">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-e8a13a" alt="MIT license"></a>
</p>

<p align="center">
  <b>New in 1.1</b> &nbsp; <a href="#automation">CLI and AI agents</a> · <a href="#profiles">Display profiles</a> · <a href="docs/guide/automation.md#close-the-lid-during-a-job">Closed-lid jobs</a>
</p>

<p align="center">
  <img src=".github/assets/hero.webp" width="880" alt="Candela: the headline The display software Apple forgot to ship, beside a display's page, the Health pane, the heat map, and the menu-bar controls">
</p>

Turn on OLED Care to dim static parts of your screen and keep a local record of where your panel gets the most light. When you step away, your displays can sleep while a build or a coding agent keeps working on your Mac.

If Candela is useful to you, **star this repository** to help other Mac users find it.

## Automation

Run a build with an eight-hour limit on keeping your Mac awake. If the build finishes after four hours, Candela releases its hold then.

```sh
candela awake --max 8h -- make build
```

1. [Install Candela](#install) and open **Settings → Automation**. Click **Install** beside **Command line**. Add `~/.local/bin` to your `PATH` if needed.
2. Enable **Allow local commands** and **Allow commands to keep the Mac awake**. These permissions apply to programs running under your Mac account. Display controls have separate permissions.
3. Keep Candela open and try `candela awake --max 1m -- sleep 10`. Watch the session appear in Automation and finish after ten seconds. Replace `sleep 10` with your own command.

The time limit ends the hold. It doesn't kill the command or force your Mac to sleep. [Working with the lid closed](docs/guide/automation.md#close-the-lid-during-a-job) requires a helper, permission and the `--lid-closed` flag.

**Using an AI coding agent?** Click **Install** beside **Agent skill** in Automation, then restart your agent. The [bundled skill](Candela/Resources/candela/SKILL.md) teaches it to check permissions, inspect displays and manage its own jobs. Installing the skill grants no permissions.

[Run an overnight job](https://candela.fyi/guides/keep-mac-awake-for-a-job/) · [Automation reference](docs/guide/automation.md) · [Display commands](docs/guide/display-cli.md)

## Profiles

Dim both monitors and lower the volume on just one with an **Evening** profile. Choose what to save per display, then switch from the menu bar or with a keyboard shortcut. You can also save a resolution and refresh rate together, or save HDR on its own for a display.

<p align="center">
  <img src=".github/assets/profile-shortcut.png" width="720" alt="Saving an Evening profile in Candela with a keyboard shortcut and brightness levels for three displays">
</p>

To preview the changes from Terminal, enable **Read display information** in Automation and use the name of a saved profile.

```sh
candela --json profile apply "Evening" --dry-run
```

[Create a profile and assign a shortcut](docs/guide/display-profiles.md)

## Display care and controls

<table>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/health.gif" alt="The Health pane and its exposure heat map">
      <h3>Health</h3>
      A map of where an enrolled panel has been lit, kept as a coarse grid so nothing on your screen is stored. Turn on measurement and it fills in from real readings. Panel hours and per-app time come with it, and the whole record exports as one integrity-checked file.
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/protection.webp" alt="OLED Care: an enrolled panel with its exposure thumbnail, and the menu bar and Dock auto-hide switches">
      <h3>Protection</h3>
      Adaptive, real-time burn-in defense: Candela watches what the screen is showing and eases down bright regions that sit unchanged, while live content stays at full brightness. Alongside it, one-click auto-hide for the menu bar and Dock, dimming when you step away or lock the Mac, and display settings that survive replugs and reboots.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/checkup.webp" alt="Health shows a saved checkup with the refresh rates observed and checks blocked by HDR">
      <h3>Checkup</h3>
      A guided diagnostic for any display, new or years in: it looks for defects and wear, checks what the monitor claims against what it does, and ends in a report you keep. Every result is graded (observed, refused, not observed, self-reported).
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/controls.gif" alt="Adjusting brightness, opening Keep Display Awake options and browsing ultrawide resolutions in the menu bar">
      <h3>Controls</h3>
      Brightness, contrast and volume for external displays over DDC/CI, from the menu bar, media keys and a HUD. Software dimming below the hardware floor, an HDR toggle, every resolution the panel can show including HiDPI sizes macOS hides, plus arrangement, mirroring, rotation and virtual displays.
    </td>
  </tr>
</table>

<br>

<p align="center">
  <img src=".github/assets/setup.gif" width="720" alt="Guided setup recommending a sharper size for a display">
</p>

<p align="center"><b>It configures itself to your setup.</b> On first launch Candela finds every display, asks each what it can do, and builds the controls around the answers; a sharper size is offered where the panel supports one.</p>

## And the rest of the toolbox

- **On-screen indicators.** Preview brightness and volume feedback in Settings → Menu Bar. Choose a ring, a vertical bar, a classic macOS box or an Island around the notch.
- **Keyboard and sliders.** Choose which display responds to your keys. Show percentages, snap sliders to quarter stops or match external brightness to your laptop. [Toggle HDR under the pointer](docs/guide/everyday-controls.md#optional-hdr-shortcut) with a shortcut.
- **[Favorite resolutions](docs/guide/resolutions.md#favorites).** Star a size and refresh rate to keep it at the top of that monitor’s menu. Preview the change and keep or revert it.
- **[Saved layouts](docs/guide/arrangement.md).** Choose a main display and restore positions and rotations when you reconnect. Create a [virtual display](docs/guide/virtual-displays.md) for a headless Mac.
- **[Timers](docs/guide/everyday-controls.md).** Keep the screen awake through a presentation or pause OLED dimming on one monitor. Choose a duration or a custom end time.
- **[Diagnostics](docs/guide/diagnostics.md).** Check why a control is unavailable, inspect a failed resolution change or review a hardware report before sharing it.

## Install

Download the notarized build from [the latest release](https://github.com/Rydersel/Candela/releases/latest) or [candela.fyi](https://candela.fyi), open the disk image, and drag Candela to Applications. Or with Homebrew:

```sh
brew install --cask rydersel/tap/candela
```

Candela checks for updates on its own and asks before installing one. Updates are signed, and a build whose signature does not match is refused.

## Requirements

- macOS 14 or later, on Apple silicon.
- For hardware brightness, contrast and volume: a monitor that supports DDC/CI over the cable you are using. Most do. Write-only panels, which accept writes but answer every read with zeros, are supported and tracked by the last value sent.
- **Accessibility**, only if you want the keyboard media keys to drive an external display.
- **Screen Recording**, only if you opt into measured exposure sampling. Nothing else asks for it.
- **Background helper**, only if you want Candela to keep a MacBook awake with the lid closed.

## A note on private APIs

Some features (mode switching, virtual displays, the HDR toggle, menu-bar auto-hide) use macOS interfaces Apple does not document. They are what other tools cannot offer, and they can break when a new macOS ships. A built-in conformance check detects that, and fixes land in the open.

## Tested hardware

Every release is tested on as many different displays, connections and Macs as we can get our hands on, but no two setups are alike. If something misbehaves on yours, [open an issue](https://github.com/Rydersel/Candela/issues/new/choose) with your Mac, macOS version, monitor model and how it is connected, and we will look at it as soon as we can. A working setup is worth reporting too: it goes into the [tested hardware table](docs/HARDWARE.md).

## Documentation

- [User guides](docs/guide/index.md): OLED care, checkup, resolutions, the Diagnostics page, and advanced settings.
- [Advanced settings](docs/ADVANCED-SETTINGS.md): the `defaults write` keys behind the escape hatches.
- [Tested hardware](docs/HARDWARE.md): the monitors, connections and Macs Candela has been used on, one row per report.
- [Contributing](CONTRIBUTING.md): building from source, running the suites, and what a change is expected to state about its own verification.

## OLED protection research

I reverse-engineered my MSI MAG 341CQP to understand which protection jobs its firmware already handles and what desktop software can add. The [research appendix](docs/evidence/oled-protection/README.md) presents the evidence as five reports:

- [MSI firmware boundary](docs/evidence/oled-protection/firmware-boundary.md): recovered panel-care controls and the limits of the public update.
- [Samsung source provenance](docs/evidence/oled-protection/samsung-source.md): the three official releases, source excerpts and verification hashes.
- [Simulator comparison](docs/evidence/oled-protection/simulator-comparison.md): how two generations respond differently to the same controlled input.
- [Camera measurement](docs/evidence/oled-protection/camera-measurement.md): the setup, calibration, uncertainty and 43 decoded positions.
- [Orbit comparison](docs/evidence/oled-protection/orbit-comparison.md): why the measured route rejects exact execution of the published table, despite local matches.

The reports distinguish physical observations, source analysis and model predictions. They explain complementary roles for desktop software and the monitor; they do not establish a measured improvement in panel life. The [simulator and tests](tools/pontusm-sim/README.md) and documented data supplements are available for checking the results.

## Credits

- [MonitorControl](https://github.com/MonitorControl/MonitorControl): parts of the display-control engine, adapted under the MIT license. Details in [THIRD-PARTY-LICENSES.md](THIRD-PARTY-LICENSES.md).
- [Sparkle](https://sparkle-project.org): in-app updates.
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts): the shortcut recorder.

## License

[MIT](LICENSE).
