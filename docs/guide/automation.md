# Keep a Mac awake for a job

An overnight build can finish early. Wrap the command to give it up to eight
hours and release the hold as soon as the build exits.

```sh
candela awake --name "Overnight build" --max 8h -- make build
```

The Mac stays awake while its screens can sleep. Closing a MacBook still
allows sleep unless you also request lid closure. Other apps and manual holds
can keep the Mac awake after your job ends. Candela never forces sleep.

## First use

1. Open Candela and go to **Settings → Automation**. Install **Command line**.
   Add `~/.local/bin` to your shell's PATH or use `~/.local/bin/candela`.
2. Turn on **Allow local commands**, then **Allow commands to keep the Mac awake**. Choose a
   session limit and, on a MacBook, a battery cutoff or external power only.
3. Run `candela doctor --json` to check the app connection, command path,
   default links, background helper and permissions. Keep Candela open.
   Automation is off by default and unavailable in Safe Mode.
4. If you want to close the lid, follow the setup below. Otherwise the
   command above is ready to use.

## Close the lid during a job

Closing the lid normally puts a MacBook to sleep. Candela needs permission
to run a small helper in the background to temporarily change the Mac’s
sleep setting and put it back when the last job or timer ends.

1. Under **Keep Awake**, choose **Set Up Helper**. If you see **Update
   Helper**, finish any lid-closed timer first. The update adds support
   for ending a hold when a job finishes early.
2. If macOS opens System Settings, turn on **Candela** under background
   activity in **General → Login Items & Extensions**. On older Macs this
   pane may be called **Login Items**. If macOS asks for an administrator
   password, enter it in the system prompt. Choosing **Not Now** leaves
   the existing setup alone.
3. Return to Candela and turn on **Allow commands to keep the Mac awake
   with the lid closed**. Setup itself doesn’t start a timer. The
   [menu bar switch](everyday-controls.md#keep-the-mac-awake-with-the-lid-closed)
   starts a separate manual timer.
4. Add `--lid-closed` before the command separator. Check that the job
   appears in **Active sessions** with lid closure included before you
   close the lid. Keep the Mac on a ventilated surface.

To stop allowing lid closure for commands, turn off that switch in
Automation. To revoke background permission entirely, end all lid-closed
jobs and timers, then choose **Manage in System Settings** and turn off
Candela under background activity.

The optional `--display` flag requires its own permission. It prevents idle
display sleep. The lock screen and OLED protections still apply. There is no
need to light up a screen for a local shell job.

## Install the agent skill

Click **Install** beside **Agent skill** to link the bundled skill folder
at `~/.agents/skills/candela`. For a different location, click **Choose Another
Skills Folder…** and select the agent’s skills folder. The `candela` link
contains a regular `SKILL.md` file so agents can discover the instructions.
Restart the agent to pick up the skill.

If you see **Old file link**, click **Update Skill** to replace the old
`SKILL.md` link with the folder link. For a custom location, select the same
skills folder again and confirm **Update Skill**. If the `candela` folder
contains other files, Candela leaves the folder unchanged. Move those files
somewhere safe before trying again.

For an agent that doesn’t load skills, click **Copy Agent Instructions**
and paste into a chat. The [instructions](../../Candela/Resources/candela/SKILL.md)
ask the agent to check setup first. Installing or copying them grants no access.

The installer creates links to this copy of Candela and leaves existing
files alone. **Remove** unlinks the default installation. For a custom
folder, remove the `candela` link from that folder. Reinstall the links if you move
the app. Removing a link does not revoke permissions.

## Check readiness

`candela doctor` checks the two default locations even if the app is closed.
It cannot check custom skills folders or tell whether an agent loaded a skill.
A successful reply means the check ran. Look for `enabled` and the specific
permission you need. Use `candela capabilities` for just the grants and limits.

With local commands enabled, `candela status --json` reports active sessions
and `power` with source, battery percentage, charging state and physical lid
position. Unavailable readings are `null`. A closed lid (`power.lidClosed`)
and a manual lid-closed timer (`manualLidClosed`) are separate.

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

Use the menu bar's active session count to open Automation. You can end
one or all automated sessions there and see the last 20 ended sessions
from this launch. A manual Keep Awake timer is independent. Ending a
session releases its hold and leaves the command running. Limits are per
session. Durations use positive whole seconds, minutes or hours, such as
`90s`, `45m`, or `8h`. The default is one hour.

If the controlling script disappears without cleaning up, the maximum
duration still applies. Quitting Candela releases automated assertions.
The helper uses a renewable lease of at most 45 seconds for automated
lid closure. After a crash it attempts to restore normal sleep as the
lease expires. A separate manual lid timer can outlive the app.

## Access and troubleshooting

Permissions apply to all local processes running as your account,
including commands over SSH. The app listens on a local Unix socket.
The tool does not identify individual agents. Use non-sensitive job names.
Any local program with access can see them. Grant only the controls you
need. Turning off **Allow local commands** ends automated sessions and
pauses access. Turning it back on restores your previous permissions.

Turning off **Read display information** also revokes all display changes.
Turning off **Allow commands to keep the Mac awake** clears permission to
keep displays awake or run with the lid closed. Your time and battery
limits stay in place.

Use `candela --help` for the complete syntax and [display commands](display-cli.md)
for hardware controls. JSON replies include `ok` and, on failure, an
`error` object with `code` and `message`. A wrapped command keeps its
own output and exit status. Check standard error for cleanup failures.
