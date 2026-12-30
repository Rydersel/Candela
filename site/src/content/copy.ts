// Every user-visible string on candela.fyi. Components import from here and
// hold no copy of their own, so the two gates run in one place: the product's
// copy filter on every lead, and the editing pass on all of it.
//
// Rules that bind edits to this file:
// - No em dashes anywhere, site copy included. scripts/check-copy.sh enforces it.
// - Competitor names appear in exactly one place, the FAQ entry below, question
//   and answer both.
// - Measured claims only. Estimates are labeled as estimates in the sentence
//   that makes them, not in a footnote. The idle dim is described as the
//   shipped staged dim, not the wear-weighted dim, until that feature lands;
//   when it does, the protection body is where the claim upgrades.
// - The idle-cost sentence currently claims the budget discipline without a
//   figure: the spec's sanctioned fallback while the measured number does not
//   exist. When the performance-budget work lands its figure, the sentence
//   gains the number. It never becomes a guess.

const heroHeadline = ['The display software', 'Apple forgot to ship.'] as const

export const hero: {
  headline: typeof heroHeadline
  h1: string
  sub: string
  ctaPrimary: string
  foss: string
  release: string
  profiles: string
  automation: string
} = {
  h1: heroHeadline.join(' '),
  headline: heroHeadline,
  sub: "Reduce OLED burn-in risk, unlock more HiDPI resolutions and control every display from your Mac.",
  ctaPrimary: "Download for macOS",
  foss: "Free and open source, forever.",
  release: "New in 1.1:",
  profiles: "Profiles",
  automation: "CLI & AI agents",
}

export const desktopDescription = "Candela's settings, heat map and menu-bar controls arranged as a desk of windows over a macOS desktop."

export const githubStarLabel = "Star on GitHub"

// The hero's click-to-copy Homebrew command.
export const brew: {
  cmd: string
  hint: string
  copied: string
  failed: string
  copyLabel: string
} = {
  cmd: "brew install --cask rydersel/tap/candela",
  hint: "copy",
  copied: "copied",
  failed: "Copy failed. Select manually.",
  copyLabel: "Copy the Homebrew install command",
}

// Accessible name for the feature band's nav landmark; screen readers speak it.
export const glanceLabel = "What Candela does"

// MediaFrame's pause control labels.
export const mediaPause = "Pause"
export const mediaResume = "Play"

export const navigation = {
  label: "Primary",
  brand: "Candela",
  docs: "Docs",
  guides: "Guides",
  research: "Research",
  faq: "FAQ",
  github: "GitHub",
  download: "Download",
  skip: "Skip to content",
}

// The five-second read: every key feature, one line each, in the order the
// deep sections tell them. Most visitors never scroll past this band, so it
// has to be the whole app in miniature.
export const glance: Array<{
  id: "controls" | "profiles" | "sizes" | "layouts" | "setup" | "protection" | "checkup" | "automation" | "more"
  title: string
  line: string
}> = [
  {
    id: "protection",
    title: "Protection",
    line: "Dims an idle OLED and records where it gets lit.",
  },
  {
    id: "controls",
    title: "Controls",
    line: "Adjust brightness, contrast and volume.",
  },
  {
    id: "setup",
    title: "Setup",
    line: "Find the right settings automatically.",
  },
  {
    id: "automation",
    title: "Automation",
    line: "Let screens sleep while builds and AI agents run.",
  },
  {
    id: "sizes",
    title: "Sizes",
    line: "Find HiDPI resolutions macOS leaves out.",
  },
  {
    id: "checkup",
    title: "Checkup",
    line: "Spot dead pixels and burn-in.",
  },
  {
    id: "layouts",
    title: "Layouts",
    line: "Restore your desk when you reconnect.",
  },
  {
    id: "profiles",
    title: "Profiles",
    line: "Switch settings with one shortcut.",
  },
  {
    id: "more",
    title: "And more",
    line: "Explore more of the toolbox.",
  },
]

export type ProofItem = { title: string; body: string }

export const controls = {
  h2: "Every control, for every display.",
  lead: "Adjust brightness, volume and contrast from the menu bar or keyboard. Candela checks what the monitor actually did and explains when HDR blocks a control.",
}

export const profiles = {
  heading: "One shortcut",
  accent: "for the whole desk.",
  body: "Save a display profile for each part of your day. Dim just your laptop for the evening, or change every display at once. Switch from the menu bar or with a keyboard shortcut.",
  detail: "Choose which settings to save for each display, from brightness and volume to resolution and refresh rate. Undo brings back your previous settings.",
  link: "How to save a profile",
  watch: "Watch full size",
  example: "Example display profiles",
}

export const automation = {
  heading: 'Keep your Mac awake',
  accent: 'until the job finishes.',
  guide: 'Setup guide',
  play: 'Play film',
  example: 'A video render with Candela',
  scenes: [
    {
      label: 'Running',
      alt: 'An open MacBook showing the active video render in Candela’s Automation settings alongside an AI agent.',
      body: [
        'Start a render with Candela’s ',
        { label: 'CLI', href: '/docs/awake/' },
        ' or ask your ',
        { label: 'AI agent', href: '/docs/automation/#install-the-agent-skill' },
        ' to run the same command. Your displays can sleep either way.',
      ],
    },
    {
      label: 'Lid closed',
      alt: 'The MacBook is closed at night and the agent’s video render is still progressing.',
      body: ['Enable closed-lid access, set a time limit and close your MacBook. The render keeps going.'],
    },
    {
      label: 'Finished',
      alt: 'The render reaches 100% above the closed MacBook at sunrise.',
      body: ['When the render finishes or your time limit runs out, Candela lets your Mac sleep again.'],
    },
  ],
} as const

// Five of the 27 distinct HiDPI sizes measured on the Dell U2725QE.
// The capture was rotated. Use the landscape dimensions for this desktop.
// The 1× text strip illustrates these sizes in the order below.
export const sizes = {
  heading: 'HiDPI resolutions',
  accent: 'macOS leaves out.',
  lead: 'Candela lets you scale text and windows while keeping your display at its native resolution.',
  guide: 'Resolution guide',
  example: 'HiDPI comparison on a 4K display',
  label: 'Preview a desktop size',
  larger: 'Larger',
  smaller: 'Smaller',
  looksLike: 'Looks like',
  standard: 'Without HiDPI',
  hidpi: 'With HiDPI',
  note: 'Magnified 4K illustration. Results vary by display.',
  alt: 'The same Aa lettering at the same size. The edges look softer without HiDPI and sharper with HiDPI.',
  examples: [
    [2304, 1296],
    [2560, 1440],
    [3008, 1692],
    [3200, 1800],
    [3360, 1890],
  ],
} as const

export const layouts = {
  heading: 'Your desk,',
  accent: 'remembered.',
  lead: 'Save your layout once. When you reconnect, Candela restores each display’s position and rotation.',
  alt: 'A MacBook alongside an ultrawide monitor and a second display in portrait orientation.',
  guide: 'Saved layouts',
} as const

export const setup = {
  heading: 'The right settings,',
  accent: 'automatically.',
  lead: 'Candela detects each monitor and sets up its controls. Preview the recommended resolution before you switch.',
  alt: 'Candela detects two monitors, recommends a resolution for the portrait display and offers OLED protection for the ultrawide.',
  play: 'Play setup',
  pause: 'Pause setup',
  replay: 'Replay setup',
} as const

// Two animated concept figures, not recordings. Both grids are 240 cells
// to match the brightness grid the app stores. The
// exposure figure shows the record accumulating; the dim figure shows live
// local dimming: static high-risk regions ease down, the rest stays lit,
// and a moved window lifts its old spot at once.
export const exposureDemo: {
  figureLabel: string
} = {
  figureLabel: "An animated concept grid: cells brighten over time where the screen's static habits sit, building the exposure record.",
}

export const dimDemo: {
  phases: { lit: string; settled: string }
  figureLabel: string
} = {
  phases: {
    lit: "you move the window",
    settled: "the static parts dim, the rest stays lit",
  },
  figureLabel: "An animated demonstration of live local dimming: the static regions of a screen ease down while the active window stays bright, and moving the window restores its old region immediately.",
}

// The flagship differentiator, told as one section: the record (watches), then
// the protection spending it (adapts). The old four-station loop lives on in
// here as the section's internal story.
export const protection: {
  h2: string
  lead: string
  actProofs: ProofItem[]
  watchProofs: ProofItem[]
  recordTitle: string
} = {
  h2: "Protection that adapts while you work.",
  lead: "Candela dims an enrolled OLED when you step away, and records where it has been lit. Switch on automatic static-region dimming and it also eases down bright, unchanged regions in place while you work, leaving active content at full brightness.",
  actProofs: [
    {
      title: "Targets static hotspots",
      body: "With that switch on, toolbars, sidebars and other bright regions ease down after they stop changing, without dimming the rest of your display.",
    },
    {
      title: "Responds as content moves",
      body: "Move a window or update a region and Candela restores it to full brightness immediately.",
    },
  ],
  watchProofs: [
    {
      title: "Maps cumulative exposure",
      body: "A local exposure grid tracks where the panel has been lit and for how long. Turn on measurement and it records how brightly, from real screen readings.",
    },
    {
      title: "Attributes display time by app",
      body: "See which apps have occupied the most panel area, without Candela reading window titles or contents.",
    },
    {
      title: "Exports a portable panel record",
      body: "Take lifetime hours, exposure history and checkup runs with the display in one integrity-checked file.",
    },
  ],
  recordTitle: "See what your panel has been through.",
}

export const checkup = {
  heading: 'Spot dead pixels',
  accent: 'and burn-in.',
  lead: 'Guided checkups also help you spot uneven lighting and test HDR and refresh rates. Compare saved reports to track wear over time.',
  guide: 'Checkup guide',
  example: 'Magnified example of a dead pixel',
  hint: 'Switch colors to spot the dead pixel in this example.',
  fields: [
    { key: 'white', label: 'White', alt: 'One dark pixel surrounded by lit red, green and blue subpixels in a white field.' },
    { key: 'red', label: 'Red', alt: 'The same pixel stays dark on a red field.' },
    { key: 'green', label: 'Green', alt: 'The same pixel stays dark on a green field.' },
    { key: 'blue', label: 'Blue', alt: 'The same pixel stays dark on a blue field.' },
  ],
} as const

export const more = {
  heading: 'And the rest of',
  accent: 'the toolbox.',
  items: [
    {
      id: 'profiles',
      title: 'Display profiles',
      body: 'Switch brightness, volume and resolution together with one shortcut.',
    },
    {
      id: 'cli',
      title: 'Command line (CLI)',
      body: 'Adjust brightness, preview resolutions or switch profiles over SSH or in Terminal.',
    },
    {
      id: 'agent',
      title: 'AI agent skill',
      body: 'Install the skill in one click. Choose what agents can control.',
    },
    {
      id: 'awake',
      title: 'Keep Awake',
      body: 'Keep displays on or let jobs finish with your MacBook lid closed.',
    },
    {
      id: 'layouts',
      title: 'Display arrangement',
      body: 'Position and rotate displays, then choose your main screen.',
    },
    {
      id: 'virtual',
      title: 'Virtual displays',
      body: 'Record or share a separate desktop.',
    },
    {
      id: 'shortcuts',
      title: 'Keyboard shortcuts',
      body: 'Set your own keys for brightness, volume, mute and HDR.',
    },
    {
      id: 'brightness',
      title: 'Brightness and sliders',
      body: 'Match your laptop’s brightness or dim below the hardware minimum.',
    },
    {
      id: 'favorites',
      title: 'Favorite resolutions',
      body: 'Pin a size and refresh rate to your menu.',
    },
    {
      id: 'diagnostics',
      title: 'Display diagnostics',
      body: 'See why a control is unavailable or a resolution change failed.',
    },
    {
      id: 'indicators',
      title: 'On-screen indicators',
      body: 'Show brightness and volume in a ring, a bar or around the notch.',
    },
    {
      id: 'more',
      title: 'And more',
      body: 'Explore the Candela docs',
      href: '/docs/',
    },
  ],
} as const

export const trust = {
  heading: 'Your display data',
  accent: 'stays on your Mac.',
  body: 'Everything from display setup to OLED protection runs locally.',
  telemetry: 'Candela requires no account and sends no usage telemetry.',
  link: 'Privacy details',
} as const

// Heading for the FAQ section: a wayfinding label, not a lead.
export const faqH2 = "FAQ"

export const faq: Array<{ q: string; a: string }> = [
  {
    q: "How is this different from MonitorControl or BetterDisplay?",
    a: "MonitorControl handles daily controls well, while BetterDisplay is a deeper display toolbox. Candela's difference is the care layer: exposure maps, active OLED protection, checkups, and a record of panel use. If you run two display utilities, let only one control a panel's hardware settings.",
  },
  {
    q: "My monitor has its own OLED care. Isn't that enough?",
    a: "Keep it on; Candela never touches it. Pixel shift, static-screen dimming and the refresh cycle are the only protections that run inside the panel. But the monitor only sees a video signal. It cannot tell your Dock from a still photo, whether you are at the desk, or which display you are looking at, so it has to dim cautiously, and it keeps no record you can read. Candela works from what the Mac knows, so it can protect harder without getting in your way, and it shows you where the wear is going. Think of it like a seatbelt and an airbag: both are protection, they cover different situations, and you would still want both in a car.",
  },
  {
    q: "What do I need to run it?",
    a: "macOS 14 Sonoma or later on an Apple Silicon Mac. Most DisplayPort, HDMI and USB-C connections carry the display controls Candela needs, but some docks and adapters block them. Diagnostics shows what each connected display supports.",
  },
  {
    q: "What permissions does it ask for, and why?",
    a: "Accessibility lets your keyboard's brightness and volume keys control external displays. Screen Recording is optional and is what turns on measured exposure sampling. Without it, a display you enroll still records its hours and which app held which part of it, and the heat map waits for real readings rather than drawing an estimate. Nothing is uploaded.",
  },
  {
    q: "My monitor ignores every read. Does it still work?",
    a: "Yes. Some monitors accept changes but report no useful values. Candela keeps the last value it successfully wrote and labels it as last written, never measured. Checkup marks unanswered questions as not observed instead of inventing a result.",
  },
]

export const footer: { note: string } = {
  note: "Candela is free and open source, MIT licensed.",
}

// Guides: for people who arrive with a question and no idea Candela exists. The
// lead is the section's first sentence, so the copy filter binds it.
export const guides: {
  kicker: string
  h1: string
  lead: string
  listLabel: string
  updated: string
  tryPillars: string[]
  more: string
} = {
  kicker: "Candela",
  h1: "Guides",
  lead: "Check a new monitor, look after an OLED, control brightness and let your screens sleep during overnight jobs on a Mac.",
  listLabel: "Guides",
  updated: "Updated",
  tryPillars: ["Panel health", "Burn-in protection", "Display profiles", "CLI and automation"],
  more: "More guides",
}

export const research = {
  ...guides,
  h1: "Research",
  lead: "Investigations into display engineering, with source code, measurements and evidence you can inspect.",
  listLabel: "Research articles",
  more: "More research",
}

export const privacy = {
  h1: "Privacy, without the vague parts.",
  lead: "Candela's website analytics are anonymous to Candela and first-party only. A random, short-lived cookie distinguishes one browser for 24 hours so we can count visits and whether that browser chooses Download or GitHub. There are no cross-site cookies.",
  control: "Website analytics are enabled by default. Opting out stops both Candela's first-party funnel and Cloudflare Web Analytics in this browser. You can opt back in at any time.",
  app: "The Candela app performs display analysis locally. It requires no account, sends no screen samples to Candela, and uploads no display-health record. Its one request to candela.fyi is the update check, which names the app's version and nothing about you or your display. The site counts those checks by app version and day, keeps no address and sets no cookie. The browser opt-out above does not reach the app. Turning off automatic checks in the app's About pane stops the scheduled request; pressing Check for Updates still fetches the feed, and that check is counted too.",
  does: [
    "Counts pageviews and anonymous 24-hour browser windows.",
    "Counts the app's update checks by app version and day. That is the request Sparkle already makes for the update feed; nothing is added to it, and the version is the only thing read from it.",
    "Counts Download attempts and GitHub clicks, including which header, hero, footer or guide link was used, or whether the download came from the GitHub README's button.",
    "Records coarse country, device category and external referrer hostname.",
    "Produces anonymous daily statistics and operational counts.",
    "Keeps a charting copy of the same counts (event, placement, country and device category for the website; app version alone for update checks) in Cloudflare's Workers Analytics Engine, which expires on its own after about 90 days.",
    "Uses one host-only measurement cookie restricted to candela.fyi.",
  ],
  doesNot: [
    "Identify a human or create an account or personal profile.",
    "Store IP addresses, full user agents, fingerprints or advertising identifiers.",
    "Record full URLs, query strings, referrer paths, scrolling or interaction histories.",
    "Follow a browser across websites, sell data, share it for advertising or use cross-site cookies.",
    "Upload display information collected by the Candela app.",
  ],
  retention: [
    "The random measurement cookie expires after 24 hours. It contains no name, account, email, IP address, fingerprint or advertising identifier, and it is never sent to another website.",
    "A one-way derived browser-window key is retained for seven days so completed visit-to-action cohorts can be counted. The raw random cookie value is never stored in the database. After seven days, linkable rows are deleted and only thresholded anonymous totals remain. Groups smaller than ten browser windows are folded into other.",
    "A 24-hour browser window is not a person. Two browsers on one Mac count separately, and a returning browser receives a new random window after the prior one expires. Anonymous totals already produced cannot be traced back to a browser and cannot be selectively removed.",
    "The app's update checks are daily totals by version and nothing else: no address, no cookie, no browser-window key, so nothing in them points back to a particular install. The charting copy expires after about 90 days; the daily totals are anonymous and are kept.",
  ],
  source: "Candela is public, including the analytics implementation. The Functions, schema, retention Worker, report command and this disclosure can all be inspected in the source code.",
}

// Terms: for a stranger deciding whether to trust a download from an
// independent developer.
export const terms = {
  kicker: "Candela website and app",
  h1: "Terms, in plain words.",
  lead: "Candela is made and published by Ryder Selikow, an independent developer. These terms cover candela.fyi, the downloads it links to, and the update feed the app checks. The app itself is open source under the MIT license, which is the document that governs copying, changing and redistributing it.",
  effective: "Effective 2 September 2026.",
  who: {
    h2: "Who is behind Candela",
    body: [
      "Ryder Selikow, working independently, not a company. The source code, the release history and every hardware finding behind the app are public at github.com/Rydersel/Candela.",
      "Questions, problems and requests go to ryder@candela.fyi. Security reports have their own path, described in the repository's SECURITY.md.",
    ],
  },
  license: {
    h2: "The software is MIT licensed",
    body: [
      "Candela is free. There is no paid tier, no account and no subscription, and nothing on this site asks you to create one. You may use, copy, modify and redistribute the app under the MIT license, whose full text ships with every download and sits in the repository as LICENSE. Portions derived from other open source projects are credited in THIRD-PARTY-LICENSES.md.",
      "The MIT license is the legal document for the software. Where these terms and the license say different things about the software, the license wins.",
    ],
  },
  hardware: {
    h2: "Your display hardware",
    body: [
      "Candela changes settings on your monitor. It sends DDC/CI commands over the display cable to adjust brightness, contrast, volume, input and related controls, applies software dimming, can create virtual displays, and records how your panel is used so it can report wear. By running it, you accept that it will change what your display is doing.",
      "Monitors implement DDC/CI inconsistently. Some ignore commands, some report values they do not honour, and some misbehave. Candela is built to verify what actually happened and to be reversible: Safe Mode exists, risky changes ask for confirmation and revert on their own, and one feature was removed before release because it could blank a panel with no recovery from inside the app. That is care, not a guarantee. Candela cannot promise how a given display will respond, and you use it with your own hardware at your own risk.",
    ],
  },
  countOn: {
    h2: "What you can count on",
    items: [
      "No account, no sign-in and no payment, on this site or in the app.",
      "Display analysis runs on your Mac. The app uploads no screen content and no display-health record.",
      "Downloads come only from the GitHub release page and the Homebrew tap, signed with a Developer ID and notarized by Apple.",
      "The website's analytics are first-party and anonymous, and you can turn them off. The Privacy page describes exactly what is recorded.",
    ],
  },
  agreeTo: {
    h2: "What you agree to",
    items: [
      "You use the app and the site as they are, with your own hardware, at your own risk.",
      "You follow the MIT license when you copy, change or redistribute the software.",
      "You do not present a modified build as the official Candela release, and you do not use the site or the app to break the law or someone else's rights.",
      "You do not attack, scrape or overload candela.fyi, including its analytics and update endpoints.",
    ],
  },
  updates: {
    h2: "Updates",
    body: [
      "The app checks candela.fyi for new versions. That request carries no account and no information about your display. The site counts those checks by app version and day so it can see which versions are still in use; the Privacy page describes it in full. Each update is signed with a key the app verifies before installing, is notarized by Apple before it is published, and the app asks before installing one.",
    ],
  },
  warranty: {
    h2: "No warranty, and the limits of liability",
    body: [
      "Candela and candela.fyi are provided as they are, without warranty of any kind, express or implied, including any warranty of merchantability, fitness for a particular purpose and non-infringement. To the extent the law allows, Ryder Selikow is not liable for any claim, damage or other liability arising from the software or the site, including damage to a display or other hardware, whether in contract, tort or otherwise. This restates the MIT license's disclaimer in plain words; the license text controls for the software.",
    ],
  },
  site: {
    h2: "The website",
    body: [
      "candela.fyi exists to describe the app, link to its downloads and host the update feed. Its pages, guides and images are written by the developer and may change or be removed at any time. The Candela name and icon identify this project and its official releases.",
    ],
  },
  changes: {
    h2: "Changes to these terms",
    body: [
      "This page can change. The effective date above moves when it does, and because the site lives in the public repository, every revision is in the commit history with its reason. Continuing to use the site or the app after a change means the current terms apply.",
    ],
  },
  source: "This page is part of the public repository, next to the license, the third-party credits and the security policy it refers to.",
}

export const oledStory = {
  heading: 'Protect your OLED.',
  accent: 'While you work.',
  play: 'Play film',
  duration: '0:50',
  close: 'Close film',
  guide: 'OLED Care guide',
  pause: 'Pause animation',
  resume: 'Resume animation',
  replay: 'Replay animation',
  scenes: [
    {
      label: 'Exposure',
      description: 'Candela maps light exposure across 240 zones. It can dim bright, static areas without dimming your active window.',
      alt: 'A 3D illustration of the exposure grid. The peaks trace the bright, stationary window on the left.',
    },
    {
      label: 'Dimming',
      description: 'Enable automatic dimming for bright areas that stay still in background windows. The more exposure, the deeper the dimming.',
      alt: 'The white page on the left dims while the notes you’re editing on the right stay bright.',
    },
    {
      label: 'Restore',
      description: 'Move your pointer over a dimmed window to bring it back to full brightness. No need to switch apps.',
      alt: 'The pointer moves over the page and the page brightens again.',
    },
    {
      label: 'History',
      description: 'Open Health to see where your OLED has received the most light. Review screen time by app or export the display’s history.',
      alt: 'Candela Health shows the exposure record from 243 hours on a MAG 341C OLED.',
    },
  ],
}
