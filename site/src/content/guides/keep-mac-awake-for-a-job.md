---
title: How to keep a Mac awake for a job while the displays sleep
description: "Run an overnight build or AI coding agent with a time limit, let your monitors sleep and release the hold when the work finishes. Includes optional closed-lid setup."
published: 2026-12-21
updated: 2026-12-21
checkedOn: macOS 27
order: 40
hero: /guides/img/overnight.svg
image: /guides/img/social-overnight.png
---

An overnight build needs the Mac to stay awake. Your OLED monitor can go dark. If you start a build at 10 PM and it finishes at 2 AM, you probably want the Mac free to sleep then, even if you gave the build until morning.

Candela 1.1 lets you set both conditions. It asks macOS to keep the Mac awake until the command exits or the time limit expires, whichever comes first. Other apps and timers can still keep your Mac awake.

## Try it in ten seconds

1. Open Candela and go to **Settings → Automation**. Click **Install** beside **Command line**.
2. Enable **Allow local commands** and **Allow commands to keep the Mac awake**. These permissions apply to all programs running under your Mac account. Leave display controls off for this example.
3. Keep Candela open. On a MacBook, connect power and leave the lid open for this first test.
4. In Terminal, run the following command. If your shell can't find `candela`, use `~/.local/bin/candela` or add `~/.local/bin` to your `PATH`.

```sh
candela awake --max 1m -- sleep 10
```

Look under **Active sessions** in Automation. The command pauses for ten seconds, then its session ends with fifty seconds left on the clock. The one-minute limit applies to Candela's request to keep your Mac awake. It never sets a sleep timer for your displays.

## Run the real job

Set **Maximum session length** to at least eight hours for this example. On a MacBook you can also require external power or choose a battery level at which to end the session. Run this from a project with a `make build` target, or replace everything after `--` with your own foreground command.

```sh
candela awake --max 8h -- make build
```

If the build is still running at the eight-hour mark, Candela releases its hold. It leaves the build running, so the Mac may sleep before the work finishes. If your command starts a background process and exits, the hold ends with the original command.

Leave out `--display` to let your monitors follow their normal sleep settings. You can lock the Mac and walk away. To release a hold early, open **Automation** and choose **End** beside that job. Other sessions continue independently.

## Give a coding agent the same controls

In **Settings → Automation**, click **Install** beside **Agent skill** and restart your agent. For agents that don't load skills, use **Copy Agent Instructions** and paste them into the chat. Installing the [skill](https://github.com/Rydersel/Candela/blob/main/Candela/Resources/candela/SKILL.md) gives the agent instructions. You still choose the permissions in Candela.

Try asking your agent to do this in a local project.

> Check Candela's permissions first. Run the tests and keep this Mac awake for up to two hours while they run. Let the displays sleep and release the hold when the tests finish or stop.

Use this for work running on the Mac. If your agent runs entirely on a remote server, the server can keep working while your Mac sleeps.

## Close the lid on a MacBook

Closing the lid normally lets your MacBook sleep. For closed-lid work, choose **Set Up Helper** under **Automation → Keep Awake** and follow the macOS approval steps. The background helper temporarily changes the system sleep setting and restores it when the last closed-lid session ends.

Enable **Allow commands to keep the Mac awake with the lid closed**. Add `--lid-closed` before the separator.

```sh
candela awake --max 8h --lid-closed -- make build
```

Check for **Lid can close** in Active sessions first. Leave your Mac on a ventilated surface. Keep Candela running for the duration of an automated job.

## Check your setup

Run `candela doctor --json` to check the connection, permissions and helper status. Run `candela awake list` to see active jobs and deadlines. The [command-line guide](https://github.com/Rydersel/Candela/blob/main/docs/guide/automation.md) covers scripts with multiple steps and how to remove access.
