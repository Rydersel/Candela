---
name: candela
description: Keep a local Mac awake for unattended or overnight work, including authorized lid closure, and release the hold when work ends. Use for Candela display control requests too. Skip jobs running entirely on another host.
---

# Candela

Run `candela --json doctor` on the Mac doing the work. Check `enabled`, then `permissions` and `helper`. A successful check alone grants no access. If the command is missing from PATH, try `~/.local/bin/candela` or `/Applications/Candela.app/Contents/Helpers/candela`. The app must be running. Report missing grants or helper setup to the user. Never bypass a denial or change automation permissions.

## Unattended work

Check `candela --json status` for current sessions, power source, battery and lid position. A null sensor value means unknown. A physical lid position does not indicate whether a hold is active. Skip a local hold for work running entirely on another host.

Prefer wrapping the foreground job. For example, `candela awake --name "Build" --max 8h -- make build` releases the hold when the child exits. Choose a time limit within the user's window and maxHours. Expiration ends the hold even if the command continues. The wrapper cannot track a daemon that detaches.

- Request `--lid-closed` only for intended lid closure with lidClosed available. Confirm that the session started before telling the user they can close the lid.
- Let screens sleep unless the user needs them lit and displayAwake is granted. Only then use `--display`.
- For several steps, generate a private retry key with `uuidgen`. Run `candela --json awake start --name "Overnight work" --max 8h --key "$key"` with the needed flags. Save session.id privately. On an uncertain reply retry the same key and arguments while the session is active.
- Arrange cleanup on completion, cancellation, failure or a handoff that ends local work. Run `candela --json awake stop --id "$id"`. Stop only holds you created. Report any unconfirmed cleanup. Never extend a session past the user's window.

## Display requests

For an explicitly requested profile, use `candela --json profile list` and `candela --json profile apply "Evening" --dry-run` with the requested name. Check every `control` and `target` in `displays`. A display can appear several times. Apply without `--dry-run` only when `complete` is true and `missingPermissions` is empty. Otherwise ask the user to review the profile in Candela. Report skipped, failed or unverified controls. Never retry a partial change automatically. Profile changes persist after the job finishes.

If `requiresLocalConfirmation` is true, request a preview only with a person at the Mac. A `preview_requested` result means just one display mode is pending. Report this and wait for the user to choose Keep. Never confirm for them or loop over previews. Check `preview.id` and `preview.state` with `display info` using the returned `displayID`. Only after a confirmed Keep and an explicit request to continue, repeat the dry run for the remaining changes.

Start with `candela --json display list`. Confirm the intended display and its available actions. Prefer its unique selector in scripts. Numeric IDs can change on reconnect. Never guess between matches.

- Use `candela --help` for ranges. A signed value like `-5` is relative. After an uncertain reply, inspect `display info TARGET` before retrying. Repeating the same step can apply it twice.
- Check `verification` and `readback`. Device units can differ from slider percentages. Report unavailable verification honestly.
- For resolution, inspect `display modes TARGET`, then run `candela --json display resolution TARGET WIDTHxHEIGHT --dry-run`. Add scale and refresh rate if needed. Only request an actual preview with a person present to confirm. Match `preview.id` in `display info TARGET` and verify the outcome before reporting success. Never confirm on the user's behalf.
