# candela awake

Keep your Mac awake while a command runs. Your displays can sleep, and the hold ends when the job finishes.

## Run a command

In [Settings → Automation](automation.md#first-use), install **Command line** and allow local commands and Keep Awake. Leave Candela open and put your command after `--`.

### Overnight build

```sh
candela awake --max 8h -- make build
```

If the build finishes in two hours, Candela releases its hold then. If it takes longer than eight hours, the hold expires and the build can keep running.

### Lid closed

```sh
candela awake --lid-closed --max 8h -- make build
```

Complete [closed-lid setup](automation.md#close-the-lid-during-a-job) first. Before closing your MacBook, check that **Active sessions** shows lid closure for this job. Leave the Mac on a ventilated surface.

### Quick test

```sh
candela awake --max 1m -- sleep 10
```

Look in **Active sessions**. The session ends after ten seconds, as soon as the command exits.

## Options

| Flag | Effect |
| --- | --- |
| `--max DURATION` | Limit the hold to a whole number of seconds, minutes or hours, such as `30s`, `45m` or `8h`. Defaults to one hour. |
| `--name NAME` | Label the session. Use a name without sensitive information. |
| `--lid-closed` | Request closed-lid access on a MacBook. Requires the helper and separate permission. |
| `--display` | Keep displays awake too. Requires display wake permission. |
| `--key KEY` | With `awake start`, reuse an active session when retrying with the same key and options. |

The time limit ends the hold without stopping the command. Candela never forces sleep. A manual timer or another app can keep the Mac awake after your job ends.

## Manage sessions

The wrapper waits for the command you launch. For detached workers or jobs with several steps, start a separate session and save the returned `session.id` privately.

```sh
candela --json awake start --name "Build" --max 4h --key "$(uuidgen)"
```

List the jobs and their deadlines. The list omits stop IDs.

```sh
candela awake list
```

Set the shell variable `id` to the ID from the start response. Stop only your own session when the job finishes or is cancelled.

```sh
candela awake stop --id "$id"
```

For retries, [save the key before starting](automation.md#manage-multiple-jobs). Retrying a start with that key does not extend the deadline.

## Exit status

A wrapped command keeps its own output and exit status. Check standard error for cleanup failures. For other commands see [CLI exit codes](cli.md#exit-codes).

If the session never starts, [check permissions](troubleshooting.md#a-command-cannot-keep-the-mac-awake).
