# What is in `docs/`

Read the [Candela documentation](https://candela.fyi/docs/) online or
[browse the Markdown](guide/index.md) for this version.

| path | what it is |
|---|---|
| `guide/` | Source for the online documentation. Edit the Markdown here and follow the [site instructions](../site/README.md) to preview changes. |
| `ADVANCED-SETTINGS.md` | Settings with no user interface, driven by `defaults write`, plus the reserved key names that deliberately do nothing yet. |
| `HARDWARE.md` | The tested hardware table: monitors, connections and Macs, one row per hardware report, with what worked on each. |

Hardware verification is not published here. Every feature is checked on real
displays before it merges, and `CONTRIBUTING.md` says what a change is expected
to state about its own verification. `tools/hardware-pass/` holds the scripts
that drive a run.
