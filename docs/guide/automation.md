# Automation and AI agents

In **Settings → Automation**, choose what scripts and AI agents can do on this Mac. Automation starts off and is unavailable in Safe Mode.

**Permissions apply to all programs running under your Mac account**, including commands over SSH. Candela can’t distinguish individual agents. Grant only the controls you need.

## First use

1. Click **Install** beside **Command line**. Add `~/.local/bin` to your shell’s PATH or use `~/.local/bin/candela`.
2. Turn on **Allow local commands**. For overnight jobs, also enable **Allow commands to keep the Mac awake**.
3. Set a session limit. On a MacBook, choose a battery cutoff or require external power.
4. Keep Candela open and run `candela doctor --json` to check the connection and permissions.

Try a [timed command](awake.md) with the lid open first. The displays can sleep while the job runs.

Scripts and AI agents can also [switch display profiles](profile-cli.md). Use a dry run to check permissions and whether someone needs to confirm a change at the Mac. See the [CLI reference](cli.md) for all commands.

## Close the lid during a job

Closing a MacBook normally lets it sleep. Candela needs a background helper to change the sleep setting temporarily and restore it after the last lid-closed job or timer ends.

1. Under **Keep Awake**, choose **Set Up Helper**. If you see **Update Helper**, finish any lid-closed timer before updating.
2. If prompted, allow Candela under **System Settings → General → Login Items & Extensions → Background Activity**. On older systems, look for **Login Items**. Enter an administrator password only in the macOS prompt.
3. In Candela, enable **Allow commands to keep the Mac awake with the lid closed**. This grants permission without starting a timer.
4. Run your [command with `--lid-closed`](awake.md). Before closing the lid, check for **Lid can close** in **Active sessions**. Leave the Mac on a ventilated surface.

To revoke access, turn off the lid-closed permission. To remove background access too, end all lid-closed jobs and timers, choose **Manage in System Settings** and turn off Candela under background activity.

## Install the agent skill

Click **Install** beside **Agent skill** and restart your agent. The default location is `~/.agents/skills/candela`. For a custom location, select **Choose Another Skills Folder…**.

If your agent doesn’t load skills, use **Copy Agent Instructions** and paste the [instructions](../../Candela/Resources/candela/SKILL.md) into a chat. Neither method grants access.

<details>
<summary>Update or remove a skill</summary>

- **Old file link** means the agent has a link to a single file. Click **Update Skill** to link the folder instead. For a custom location, select the same folder again.
- If the folder contains other files, Candela leaves it alone. Move those files somewhere safe before retrying.
- **Remove** unlinks the default installation. For a custom location, remove the `candela` link from that folder. Removing a link leaves permissions unchanged.
- Reinstall the links if you move Candela.

</details>

## Check readiness

- `candela doctor` checks the default CLI and skill locations even if the app is closed. It can’t check custom skill folders or confirm that an agent loaded the skill.
- `candela capabilities` shows permissions and limits. Check `enabled` and the grant you need before starting a job.
- `candela status --json` reports sessions and power information. `power.lidClosed` is the physical lid position. `manualLidClosed` indicates a manual timer. Unavailable readings are `null`.

## Manage multiple jobs

For a foreground command, the wrapper waits for the immediate child.
A detached worker needs its own session. For a job spanning several steps,
generate a private retry key and save the returned `session.id`.

```sh
key=$(uuidgen)
candela --json awake start --name "Migration" --max 4h --key "$key"
candela --json awake list
candela --json status
```

On completion or cancellation, use `candela awake stop --id "$id"` with
the ID from the start response. Retrying a start with the same key and
options returns the same active session without extending it. Keep both
values private. A list shows names and deadlines and omits stop IDs.

Click the active session count in the menu bar to end one or all automated sessions. Automation also shows the last 20 ended sessions from this launch. Ending a session releases the hold and leaves the command running.

If the script disappears, the time limit still applies. Quitting or updating Candela ends automated sessions. The helper releases automated lid holds when it detects that Candela has exited, even after a crash. If it can’t confirm the exit, the hold expires within 45 seconds of the last renewal. A [manual lid timer](everyday-controls.md#keep-the-mac-awake-with-the-lid-closed) keeps its own deadline.

## Access and troubleshooting

Use non-sensitive session names. Other local programs with access can see them.

- Turn off **Allow local commands** to end automated sessions and pause access. Turning it back on restores your previous grants.
- Turn off **Read display information** to revoke display changes too.
- Turn off **Allow commands to keep the Mac awake** to clear display wake and lid-closed access. Time and battery limits stay in place.

See [Troubleshooting](troubleshooting.md) for missing commands or jobs that won’t start.
