<p align="center">
  <img src=".github/assets/icon.png" width="128" height="128" alt="Candela app icon">
</p>

<h1 align="center">Candela</h1>

<p align="center">
  <b>Candela protects your displays from burn-in and wear.</b><br>
  Panel health, a checkup for defects, brightness, volume, HiDPI scaling, and a CLI for automation and CI.<br>
  Free and open source, for macOS.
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
  <b>New in 1.1</b> &nbsp; <a href="#display-profiles">Display profiles</a> · <a href="#command-line-and-ai-agents">CLI and AI agents</a> · <a href="https://candela.fyi/docs/automation/#close-the-lid-during-a-job">Closed-lid jobs</a> · <a href="https://candela.fyi/docs/">Documentation</a>
</p>

<table>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/health.gif" alt="The Health pane and its exposure heat map">
      <p><strong>Health</strong></p>
      <p>Track panel hours, see where your screen gets the most light and run a <a href="https://candela.fyi/docs/checkup/">checkup</a> for defects.</p>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/protection.webp" alt="OLED Care with one enrolled display and options to hide the menu bar and Dock">
      <p><strong>Protection</strong></p>
      <p>Dim static areas in background windows and lower brightness when you step away to reduce OLED burn-in risk.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/automation.webp" alt="Automation keeping the Mac awake for a website build while the displays can sleep">
      <p><strong>Automation</strong></p>
      <p>Use the <a href="#command-line-and-ai-agents">CLI</a> to run overnight builds or AI agents with your MacBook’s lid closed.</p>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/controls.gif" alt="Adjusting brightness, opening Keep Display Awake options and browsing ultrawide resolutions in the menu bar">
      <p><strong>Controls</strong></p>
      <p>Adjust brightness, volume, HDR and HiDPI scaling. Switch <a href="#display-profiles">display profiles</a> with a keyboard shortcut.</p>
    </td>
  </tr>
</table>

<p align="center">If Candela helps you, <b>star this repository</b> to help other Mac users find it.</p>

## Display profiles

Dim both monitors and lower the volume on just one with an **Evening** profile. Choose what to save per display, then switch from the menu bar or with a keyboard shortcut. You can also save a resolution and refresh rate together, or save HDR on its own for a display.

<p align="center">
  <img src=".github/assets/profile-shortcut.png" width="720" alt="Saving an Evening profile in Candela with a keyboard shortcut and brightness levels for three displays">
</p>

[Create a profile and assign a shortcut](https://candela.fyi/docs/display-profiles/) · [Switch profiles from the CLI](https://candela.fyi/docs/profile-cli/)

## Command line and AI agents

Use `candela` from Terminal, a script or an AI coding agent. Local commands are off by default. You choose what programs running under your Mac account can read and change.

1. [Install Candela](#install) and open **Settings → Automation**. Click **Install** beside **Command line**. Add `~/.local/bin` to your `PATH` if needed.
2. Enable **Allow local commands** and **Allow commands to keep the Mac awake**. Display controls have separate permissions.
3. Keep Candela open and try `candela awake --max 1m -- sleep 10`. Watch the session appear in Automation and finish after ten seconds.

**Using an AI coding agent?** Click **Install** beside **Agent skill** in Automation, then restart your agent. The [bundled skill](Candela/Resources/candela/SKILL.md) teaches it to check permissions, inspect displays and manage its own jobs. Installing the skill grants no permissions.

**Run a build while the displays sleep.** Candela releases its hold when the build finishes or eight hours pass, whichever comes first. The time limit leaves the build running.

```sh
candela awake --max 8h -- make build
```

For [closed-lid jobs](https://candela.fyi/docs/automation/#close-the-lid-during-a-job), approve the background helper, enable lid-closed access and add `--lid-closed` before `--`.

**Preview a profile without changing your displays.** Enable **Read display information** in Automation and use the name of a saved profile.

```sh
candela --json profile apply "Evening" --dry-run
```

To switch profiles, run `candela profile apply "Evening"` after checking permissions. Changes persist after the job ends. Resolution and refresh rate changes require confirmation on the Mac.

[Run an overnight job](https://candela.fyi/guides/keep-mac-awake-for-a-job/) · [CLI reference](https://candela.fyi/docs/cli/) · [Display commands](https://candela.fyi/docs/display-cli/) · [Profile commands](https://candela.fyi/docs/profile-cli/)

## Guided setup

<p align="center">
  <img src=".github/assets/setup.gif" width="720" alt="Guided setup recommending a sharper size for a display">
</p>

<p align="center">On first launch, Candela checks which controls each display supports and suggests a sharper size when available.</p>

## And the rest of the toolbox

- **On-screen indicators.** Preview brightness and volume feedback in Settings → Menu Bar. Choose a ring, a vertical bar, a classic macOS box or an Island around the notch.
- **Keyboard and sliders.** Choose which display responds to your keys. Show percentages, snap sliders to quarter stops or match external brightness to your laptop. [Toggle HDR under the pointer](https://candela.fyi/docs/everyday-controls/#optional-hdr-shortcut) with a shortcut.
- **[Favorite resolutions](https://candela.fyi/docs/resolutions/#favorites).** Star a size and refresh rate to keep it at the top of that monitor’s menu. Preview the change and keep or revert it.
- **[Saved layouts](https://candela.fyi/docs/display-setups/).** [Choose a main display](https://candela.fyi/docs/arrangement/) and restore positions and rotations when you reconnect. Create a [virtual display](https://candela.fyi/docs/virtual-displays/) for a headless Mac.
- **[Timers](https://candela.fyi/docs/everyday-controls/).** Keep the screen awake through a presentation or pause OLED dimming on one monitor. Choose a duration or a custom end time.
- **[Diagnostics](https://candela.fyi/docs/diagnostics/).** Check why a control is unavailable, inspect a failed resolution change or review a hardware report before sharing it.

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

Every release is tested on as many different displays, connections and Macs as we can get our hands on, but no two setups are alike. If something misbehaves on yours, [report a bug](https://candela.fyi/docs/report-a-bug/) with your Mac, macOS version, monitor model and how it is connected, and we will look at it as soon as we can. A working setup is worth reporting too: it goes into the [tested hardware table](docs/HARDWARE.md).

## Documentation

Explore the [Candela documentation](https://candela.fyi/docs/) or jump to [installation](https://candela.fyi/docs/installation/), the [CLI reference](https://candela.fyi/docs/cli/) or [troubleshooting](https://candela.fyi/docs/troubleshooting/).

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
