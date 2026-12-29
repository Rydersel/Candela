# candela profile

Switch several displays at once from Terminal, a script or an AI agent. For example, an Evening profile can dim both monitors and lower the volume on just one.

[Create a profile in Candela](display-profiles.md#save-your-first-profile) first. In [Settings → Automation](automation.md#first-use), install **Command line** and enable **Allow local commands** and **Read display information**. Keep Candela open.

## Find a saved profile

List saved names, display counts and the profile that matches your current settings.

```sh
candela profile list
```

Inspect the saved settings and current values. Replace “Evening” with your profile name. Quote names that contain spaces.

```sh
candela profile info "Evening"
```

## Check before switching

A dry run checks the connected displays and permissions without changing anything. It uses the current display modes and Candela’s cached slider and HDR values.

```sh
candela --json profile apply "Evening" --dry-run
```

For **unattended jobs**, start with a brightness-only profile. Apply it only when all three checks pass.

- `complete` is true. Otherwise review `blocker` and each control’s `reason` or `warning`.
- `missingPermissions` is empty. Enable any missing controls in Automation.
- `requiresLocalConfirmation` is false. A resolution or refresh rate change needs someone at the Mac.

## Apply a profile

```sh
candela --json profile apply "Evening"
```

**Changes persist after the job ends.** The CLI has no menu Undo. To switch back later, save your usual settings as a separate profile first.

- **`applied`** means Candela finished the change.
- **`incomplete`** means some changes may already have taken effect. Check each entry in `displays` before retrying.
- **`preview_requested`** means one display mode is awaiting confirmation. The remaining settings haven’t changed yet.

## Confirm a display mode

Check the picture on the Mac. Choose **Keep** if it looks right, or **Revert** to cancel. An unanswered preview times out and reverts.

Use the returned `displayID` and `preview.id` to [check the outcome](display-cli.md#interpreting-results). After a confirmed change, repeat the dry run and explicitly apply again to continue. Never loop over previews.

<details>
<summary>Profile fields and permissions</summary>

The list counts distinct displays. Other commands report each saved `control` separately. Slider values are percentages. HDR uses 1 for on and 0 for off.

For `mode`, `target` and `current` include logical size (`width`, `height`), framebuffer size (`pixelWidth`, `pixelHeight`), `hiDPI` and `refreshHz`.

Each saved control needs permission. Check `candela capabilities`. Brightness and contrast have separate grants. Volume uses `audio`. HDR and display modes share `configuration`.

</details>
