<p align="center">
  <img src=".github/assets/icon.png" width="128" height="128" alt="Candela app icon">
</p>

<h1 align="center">Candela</h1>

<!-- When replacing the overview, update this link to the new H.264 filename in site/dist/assets. -->
<p align="center">
  <strong>Candela is a free, open-source display manager for macOS.</strong><br>
  Control external monitors, unlock more HiDPI resolutions and reduce OLED burn-in risk.<br>
  Track panel health, check for defects and automate your setup.
  <a href="https://candela.fyi/assets/candela-overview-BXuzwYrG.mp4">Watch&nbsp;overview&nbsp;(1:26)</a>
</p>

<p align="center">
  <a href="https://candela.fyi/download?placement=readme"><img src=".github/assets/download-macos.png" height="45" alt="Download Candela for macOS"></a>
  &nbsp;
  <a href="#install"><img src=".github/assets/install-homebrew.png" height="45" alt="Install with Homebrew"></a>
  &nbsp;
  <a href="https://candela.fyi"><img src=".github/assets/visit-site.png" height="45" alt="Visit candela.fyi"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-e8a13a" alt="macOS 14 or later">&nbsp;<img src="https://img.shields.io/github/downloads/Rydersel/Candela/total?label=downloads" alt="Downloads">
  <img src="https://img.shields.io/badge/signed%20%26%20notarized-Apple-e8a13a" alt="Signed and notarized">&nbsp;<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-e8a13a" alt="MIT license"></a>
</p>


<p align="center">
  <img src=".github/assets/readme/overview.webp" width="100%" alt="The display software Apple forgot to ship. Display controls, OLED burn-in protection, panel health and automation. Free and open source.">
</p>

<p align="center">
  <strong>New in 1.1</strong> &nbsp; <a href="#display-profiles">Display&nbsp;profiles</a> ·
  <a href="#command-line-and-ai-agents">CLI&nbsp;and&nbsp;AI&nbsp;agents</a> ·
  <a href="https://candela.fyi/docs/automation/#close-the-lid-during-a-job">Closed-lid&nbsp;jobs</a> ·
  <a href="https://candela.fyi/docs/">Documentation</a>
</p>

## Install

[**Download for macOS**](https://candela.fyi/download?placement=readme), open the disk image and drag Candela to **Applications**. Or install with Homebrew.

```sh
brew install --cask rydersel/tap/candela
```

Requires Apple silicon and macOS 14 or later. [Releases](https://github.com/Rydersel/Candela/releases/latest) · [Build from source](https://candela.fyi/docs/installation/#build-from-github)

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="https://candela.fyi/#protection">
        <picture>
          <source media="(prefers-reduced-motion: reduce)" srcset=".github/assets/readme/oled-still.webp">
          <img src=".github/assets/readme/oled.webp" width="100%" alt="Opening the Heat Map from Health to compare the OLED’s exposure history with its brightness right now.">
        </picture>
      </a>
      <h3>Protect your OLED</h3>
      <p>Candela intelligently adapts to what’s on your screen. It tracks brightness, motion and exposure across 240 zones to selectively <a href="https://candela.fyi/docs/oled-care/#automatic-static-region-dimming">dim static content</a> while keeping your work bright and helping prevent OLED burn-in.</p>
    </td>
    <td width="50%" valign="top">
      <a href="https://candela.fyi/#controls">
        <picture>
          <source media="(prefers-reduced-motion: reduce)" srcset=".github/assets/readme/menu-still.webp">
          <img src=".github/assets/readme/menu.webp" width="100%" alt="Adjusting brightness, expanding Keep Awake and browsing resolutions in Candela’s menu bar.">
        </picture>
      </a>
      <h3>External displays that feel built in</h3>
      <p>Control your external monitors just like your MacBook’s display. Adjust brightness and volume with your keyboard and fine-tune each screen from the <a href="https://candela.fyi/docs/everyday-controls/">menu bar</a>. Just the way it should be.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://candela.fyi/#sizes"><img src=".github/assets/readme/resolutions.webp" width="100%" alt="Candela recommends a 1440 × 2560 desktop size for a Dell display in portrait orientation during setup."></a>
      <h3>Resolutions macOS leaves out</h3>
      <p>Unlock additional <a href="https://candela.fyi/docs/resolutions/">HiDPI resolutions</a> that macOS leaves out and run your display at its native resolution for a crisp, pixel-perfect picture.</p>
    </td>
    <td width="50%" valign="top">
      <a href="https://candela.fyi/#automation">
        <picture>
          <source media="(prefers-reduced-motion: reduce)" srcset=".github/assets/readme/lid-still.webp">
          <img src=".github/assets/readme/lid.webp" width="100%" alt="A video render continues after the MacBook lid closes and finishes at 100 percent.">
        </picture>
      </a>
      <h3>Lid closed. Mac awake.</h3>
      <p>Run a backup, build or render with your MacBook closed. Start it with the <a href="#command-line-and-ai-agents">CLI or an AI agent</a> and your Mac can sleep again when the job finishes.</p>
    </td>
  </tr>
</table>

## Command line and AI agents

In **Settings → Automation**, install **Command line** and turn on **Allow local commands**. The [permissions you choose](https://candela.fyi/docs/automation/) apply to all programs running under your Mac account.

To run a build while your displays sleep, enable **Allow commands to keep the Mac awake** and leave Candela open.

```sh
candela awake --max 8h -- make build
```

Your Mac can sleep when the build finishes or eight hours pass. The timer won’t stop the build. [Closed-lid setup](https://candela.fyi/docs/automation/#close-the-lid-during-a-job)

**Using an AI agent?** Click **Install** beside **Agent skill** and restart your agent. The [bundled skill](Candela/Resources/candela/SKILL.md) teaches it to check permissions, control displays and manage its own jobs. Installing the skill grants no permissions.

[CLI reference](https://candela.fyi/docs/cli/) · [Control displays](https://candela.fyi/docs/display-cli/) · [Switch profiles](https://candela.fyi/docs/profile-cli/)

## And the rest of the toolbox

- <a name="display-profiles"></a>**[Display profiles](https://candela.fyi/docs/display-profiles/).** Switch brightness, volume and resolution across your desk with one shortcut.
- **[CLI](https://candela.fyi/docs/display-cli/).** Adjust brightness, preview resolutions or switch profiles in Terminal or over SSH.
- **[AI agent skill](https://candela.fyi/docs/automation/#install-the-agent-skill).** Install in one click and choose what your agents can control.
- **[Keep Awake](https://candela.fyi/docs/everyday-controls/#keep-display-awake).** Set a timer for a presentation or run a job with your MacBook lid closed.
- **[Display arrangement](https://candela.fyi/docs/arrangement/).** Choose your main screen and [restore positions and rotations](https://candela.fyi/docs/display-setups/) when you reconnect.
- **[Virtual displays](https://candela.fyi/docs/virtual-displays/).** Create up to three desktops for sharing, recording or compatible AI agents.
- **[Exposure history](https://candela.fyi/docs/oled-care/#measurement-and-the-heat-map).** See which parts of your screen get the most light over time.
- **[Display checkups](https://candela.fyi/docs/checkup/).** Check for dead pixels and uneven brightness, then compare past results.
- **[Keyboard shortcuts](https://candela.fyi/docs/everyday-controls/#optional-hdr-shortcut).** Set your own keys for brightness, volume, mute and HDR.
- **[Brightness and contrast](https://candela.fyi/docs/everyday-controls/).** Match your laptop’s brightness or dim below the hardware minimum.
- **[Favorite resolutions](https://candela.fyi/docs/resolutions/#favorites).** Pin a resolution and refresh rate to the top of a monitor’s menu.
- **[Display diagnostics](https://candela.fyi/docs/diagnostics/).** Find out why a control is unavailable or a resolution change failed.
- **[On-screen indicators](https://candela.fyi/#controls).** Show brightness and volume in a ring, a bar, a classic macOS box or around the notch.
- **[And more…](https://candela.fyi/docs/)**

## Help and development

[Guides](https://candela.fyi/guides/) · [Installation](https://candela.fyi/docs/installation/) · [Troubleshooting](https://candela.fyi/docs/troubleshooting/) · [Report a bug](https://candela.fyi/docs/report-a-bug/) · [Tested hardware](docs/HARDWARE.md) · [Advanced settings](docs/ADVANCED-SETTINGS.md) · [Contributing](CONTRIBUTING.md)

Candela is [MIT licensed](LICENSE). Thanks to [MonitorControl](https://github.com/MonitorControl/MonitorControl) for parts of the display-control engine, [Sparkle](https://sparkle-project.org) for updates and [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) for shortcut recording. [Third-party licenses](THIRD-PARTY-LICENSES.md)

If Candela helps you, please **star this repository** so other Mac users can find it.
