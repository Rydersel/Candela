# Installation

Candela requires an Apple silicon Mac running macOS 14 or later. For most people, the easiest way to get started is the Mac download.

## Download for Mac

1. [Download Candela](https://candela.fyi/download) and open the `.dmg` file.
2. Drag **Candela** into **Applications**.
3. Open Candela from Applications. Click its menu bar icon to [adjust your displays](everyday-controls.md).

You can also get the same disk image from [GitHub Releases](https://github.com/Rydersel/Candela/releases/latest). Choose the file ending in `.dmg`.

## Install with Homebrew

If you use [Homebrew](https://brew.sh/), run this in Terminal to install the app from Candela’s tap.

```sh
brew install --cask rydersel/tap/candela
```

Open Candela from Applications. For shell commands, [install the optional CLI](cli.md#first-use) separately in **Settings → Automation**.

## Build from GitHub

Use this option to work on the code. To run the signed, notarized release, use the download or Homebrew.

1. Install Xcode 26 or later with the macOS 26 SDK or newer. Select that Xcode under **Xcode → Settings → Locations → Command Line Tools**.
2. Install XcodeGen with Homebrew, then clone the repository and build in Terminal.

```sh
brew install xcodegen &&
git clone https://github.com/Rydersel/Candela.git &&
cd Candela &&
make build SIGNING=adhoc
```

This creates a local Debug app at `DerivedData/Build/Products/Debug/Candela.app` inside the checkout. It leaves Applications unchanged. Quit any running copy of Candela before opening the new build.

See the [contributor guide](../../CONTRIBUTING.md#building) for signing and testing.
