# CLI reference

Use the Candela command line tool to inspect displays, apply profiles and keep a Mac awake for scripts, CI jobs and AI agents.

## First use

In **Settings → Automation**, install **Command line** and enable **Allow local commands**. Keep Candela open. Choose [permissions](automation.md#access-and-troubleshooting) for the actions you need. They apply to all programs running under your Mac account.

Run this check in Terminal to inspect the installation, connection and permissions.

```sh
candela doctor
```

Check the grants in the result. The check can succeed even when the permission you need is off. If Terminal can’t find the tool, try [the full path](troubleshooting.md#terminal-cannot-find-candela).

## Commands

| Command | Purpose |
| --- | --- |
| `candela --help` | Show syntax, flags and exit codes. |
| `candela doctor` | Check the app, permissions, helper and default links. |
| `candela status` | Check active sessions, power and lid state. |
| `candela capabilities` | Inspect enabled permissions and limits. |
| [`candela awake`](awake.md) | Wrap a command or start, list and stop timed sessions. |
| [`candela display`](display-cli.md) | Inspect a monitor, set brightness, contrast, volume, mute or HDR, and preview resolutions. |
| [`candela profile`](profile-cli.md) | Switch several displays to a saved profile by name. Check the plan first with `--dry-run`. |

## JSON output

Use `--json` before the command or after its options for structured replies. Look for `ok`. A failure includes an `error` object with a `code` and `message`.

```sh
candela --json capabilities
```

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Success |
| 1 | Request failed |
| 2 | Invalid usage |
| 3 | Connection failed |

A command wrapped with `candela awake --` keeps its own output and exit status.

## AI agents

[Install the agent skill](automation.md#install-the-agent-skill) to give an agent instructions for checking permissions, running jobs and releasing holds. Installing the skill grants no access.
