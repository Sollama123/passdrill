<div align="center">

<img src="assets/favicon.svg" width="88" height="88" alt="Passdrill keycap">

# Passdrill

### Remember your passwords. Don't store them.

![macOS](https://img.shields.io/badge/macOS-12%2B-1C1C23)
![Swift](https://img.shields.io/badge/Swift-5%2B-F05138)
![AppKit](https://img.shields.io/badge/UI-AppKit-B8A5FF)
![Version](https://img.shields.io/badge/version-1.1.2-B8A5FF)
![Logic checks](https://img.shields.io/badge/logic-52%2F52-82E0AC)
![UI checks](https://img.shields.io/badge/UI_checks-246%2F246-82E0AC)
![Network](https://img.shields.io/badge/network-none-82E0AC)

[Website](https://sollama123.github.io/passdrill/) ·
[Live demo](https://sollama123.github.io/passdrill/#demo) ·
[Build from source](#install) ·
[Recovery report](RECOVERY_REPORT.md)

</div>

---

**Passdrill is a native macOS password trainer, not a password manager.**

Generate a password or bring your own. Type it while it's visible,
then type it from memory. When you've got it, Passdrill forgets it.

Built with Swift and AppKit. Offline, sandboxed and dependency-free.

> **[Try the interactive browser demo →](https://sollama123.github.io/passdrill/#demo)**
>
> A JavaScript port of the native password policy, generator and training
> engine. The demo does not transmit or persist practice data.
> Use a sample password in the browser; prefer the native app for real credentials.

```text
    Generate          Practice          Remember          Forget
        │                 │                 │                │
        ▼                 ▼                 ▼                ▼
   Choose policy  →  Type visibly  →  Type from memory  →   ✓
                                                          
                                               You've got it.
                                     Password removed from Passdrill.
```

## Why Passdrill?

- Train a password without creating a vault.
- Generate a new password or practice one you already have.
- Earn memory repetitions only through unassisted recall.
- Keep passwords and attempts out of persistent app settings.
- Work offline, without an account or network access.
- Practice with a keyboard-first native interface.
- Forget a password immediately with `⌘L`.

## Features

| | What you get |
|---|---|
| **Generator** | 6–64 characters, ten length presets and Custom, four character categories, exclusions and PIN mode. |
| **Symbol sets** | Standard, Common website-compatible, Easy keyboard, Simple, All ASCII punctuation and Custom. |
| **Character rules** | Exclude ambiguous or similar characters, avoid repetition, avoid adjacent duplicates and enable easy typing. |
| **Strength meter** | Eight levels from Very weak to Exceptional. The default 16-character policy displays approximately 98 bits. |
| **Practice** | Five difficulty presets, Custom goals, unlimited practice and optional consecutive memory attempts. |
| **Hints** | First, last, first and last, group starts, two-second reveal or five-second reveal. |
| **Own password** | Masked entry for 1–128 printable ASCII characters, preserving spaces. |
| **Strict mode** | No backspace, hints or reveal. Mistakes clear the input. |
| **Forgetting** | Auto-forget by default, optional confirmation and Keep practicing. |
| **Clipboard** | Host-only copies with a configurable timer and ownership checks. |
| **Privacy cover** | Covers the window when you switch away, plus configurable inactivity hiding. |
| **Display** | Continuous passwords by default; optional grouping in threes, fours or sixes, color coding and larger text. |
| **Native UI** | Auto Layout, compact mode, always on top, keyboard shortcuts and accessibility labels. |

### Password generation

The default policy uses:

- 16 characters.
- Lowercase and uppercase letters.
- Numbers and special characters.
- Ambiguous-character exclusion enabled.
- The Standard punctuation set.

Every enabled character category contributes at least one character.

The strength meter calculates the size of the allowed password space
using inclusion–exclusion when unrestricted. When repetition avoidance
is enabled, it displays a labelled upper bound instead.

These figures are search-space estimates, not a guarantee of resistance
to every attack or a measurement of user-chosen password strength.

Short passwords receive a warning below 16 characters.

## How practice works

1. **Generate or enter a password.**
   Choose a generator policy, or open **Use my own password…**.
2. **Type while visible.**
   Correct attempts earn visible repetitions.
3. **Type from memory.**
   The password hides. Correct unassisted attempts earn memory repetitions.
4. **Finish and forget.**
   Review your statistics. By default, Passdrill removes the password.

### Difficulty presets

| Difficulty | Visible | From memory | Total |
|---|---:|---:|---:|
| Quick | 2 | 3 | 5 |
| Normal | 3 | 7 | 10 |
| **Focused — app default** | **5** | **10** | **15** |
| Intensive | 5 | 20 | 25 |
| Extreme | 10 | 40 | 50 |
| Custom | 0–50 | 1–100 | 1–150 |

The browser demo starts on Quick so you can complete a short session.

### What counts?

- Visible correct attempts count toward the visible goal.
- Blind correct attempts fill memory repetitions first.
- If you hide early, additional blind attempts can fill remaining visible slots.
- Hints and reveals do not earn memory repetitions.
- Correct assisted attempts still count toward attempt accuracy.
- Requiring consecutive attempts resets memory progress on a hidden mistake or hint.
- Strict mode enforces the reset requirement.
- Unlimited practice continues until you choose Finish.

The practice field rejects paste, drag-and-drop, copy, cut and context menus.

### Practice your own password

Introduced in v1.1.1.

Choose **Use my own password…** and type or paste a password into
the masked entry field.

- Printable ASCII only.
- Between 1 and 128 characters.
- Leading, trailing and internal spaces are preserved.
- Empty and whitespace-only values are rejected.
- The generator settings remain untouched.

Generated and user-supplied passwords use the same practice machinery.

## Privacy by design

### What stays in memory?

Passwords, attempts, hints, progress, own-password input and the
application's working clipboard state are not saved as application data.

Passdrill does not log secrets or deliberately write password files.

On a fresh launch, it generates a new password rather than restoring
the previous practice session.

### What persists?

Only a defined allowlist of 37 non-sensitive preference keys in
[Settings.swift](native/Settings.swift), plus macOS window-frame state.

Custom symbols and excluded-character strings do not persist.

### Clipboard behavior

The native app uses a host-only pasteboard copy and checks the pasteboard's
change count before clearing it.

Available timeouts:

`10s` · **`20s` default** · `30s` · `60s` · `120s`

If another application changes the clipboard, Passdrill leaves it untouched.

The browser demo cannot reliably verify clipboard ownership or clear
the system clipboard. It copies only when explicitly requested.

### Privacy cover and inactivity

Switching away covers the native app.

Available inactivity hiding intervals:

`30s` · **`60s` default** · `120s` · `300s` · `Never`

### Sandbox and network

The app has one entitlement:

```text
com.apple.security.app-sandbox
```

No network client or server entitlement is enabled.

The application uses system frameworks only, including AppKit,
Foundation, Security, QuartzCore and CoreGraphics.

### Forgetting

On forgetting, replacement, auto-completion, window close or termination,
Passdrill clears its working password, cancels reveals and removes associated
typing state, hints, undo actions and its own unchanged clipboard copy.

If Ask before forgetting is enabled, the password remains available in
memory until you choose whether to continue or forget.

## Install

### Requirements

- macOS 12 or later
- Apple Command Line Tools
- Swift 5 or later
- No third-party dependencies

Install Apple's tools if necessary:

```bash
xcode-select --install
```

### Build and install

```bash
git clone https://github.com/Sollama123/passdrill.git
cd passdrill
bash native/install.sh
```

The installer:

1. Builds `dist/Passdrill.app` using `native/build.sh`.
2. Compiles optimized Swift for a macOS 12 deployment target.
3. Copies the application metadata.
4. Ad-hoc signs the app with its sandbox-only entitlements.
5. Runs `codesign --verify --strict`.
6. Moves an existing installation to `~/.Trash/Passdrill-<timestamp>.app`.
7. Installs with `ditto` into `~/Applications/Passdrill.app`.
8. Opens the application.

Passdrill is distributed here as source. No unverified binary download
is linked.

> **Signing:** Passdrill is ad-hoc signed, not notarized.
> If macOS blocks first launch, review the source and build locally.
> Depending on your macOS version, use right-click → Open or review
> the blocked application in System Settings → Privacy & Security.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| `⌘N` | Generate new password |
| `⌘R` | Reroll password |
| `⌘⇧C` | Copy password |
| `⌘⇧H` | Toggle password visibility |
| `⌘⇧R` | Restart practice |
| `⌘L` | Forget password now |
| `⌘,` | Settings |
| `⌘0` | Reset generator settings |
| `⌘H` | Hide Passdrill |
| `⌘Q` | Quit Passdrill |
| `Esc` | Dismiss an overlay or cancel own-password entry |

These are native application shortcuts. The browser demo leaves
browser-reserved shortcuts alone.

## Build and test

From the repository root:

```bash
cd native
bash build.sh

mkdir -p Tests/.build

swiftc -swift-version 5 -O \
  PasswordPolicy.swift \
  PasswordGenerator.swift \
  TrainingEngine.swift \
  Settings.swift \
  Tests/main.swift \
  -o Tests/.build/passdrill_tests

./Tests/.build/passdrill_tests "$(pwd)"
```

Run the automated native UI harness:

```bash
PASS_DRILL_UITEST=1 \
  ../dist/Passdrill.app/Contents/MacOS/Passdrill
```

The UI harness is environment-gated and inert during normal use.

### Recorded v1.1.2 results

| Suite | Result |
|---|---:|
| Logic and static checks | **52/52 passed** |
| Automated UI checks | **246/246 passed** |
| Browser logic self-tests | **62/62 passed** |

See [RECOVERY_REPORT.md](RECOVERY_REPORT.md) for the project history,
testing notes and documented limitations.

### Browser demo self-tests

Serve the repository locally:

```bash
python3 -m http.server 8000
```

Open <http://localhost:8000/?selftest=1> to run the browser logic checks.

Alternatively, run this in the browser console:

```js
window.__passdrillSelfTests()
```

The self-tests exercise password validation, generator invariants,
entropy calculations, difficulty goals and training transitions.
They do not replace browser interaction or native application tests.

## Project structure

```text
passdrill/
├── native/
│   ├── main.swift                  AppKit UI and application lifecycle
│   ├── PasswordPolicy.swift        Policies, validation and strength
│   ├── PasswordGenerator.swift     Secure constructive generation
│   ├── TrainingEngine.swift        Practice state and scoring
│   ├── Settings.swift              Allowlisted preferences
│   ├── Views.swift                 Native views and palette
│   ├── Tests/main.swift            Logic and static checks
│   ├── build.sh                    Application bundle builder
│   ├── install.sh                  Local installer
│   ├── Info.plist                  Application metadata
│   └── Passdrill.entitlements      Sandbox entitlement
├── assets/
│   ├── demo.js                     Browser port and self-tests
│   ├── site.css                    Website presentation
│   └── favicon.svg                 Passdrill keycap mark
├── index.html                      Website and interactive demo
├── .nojekyll                       Static GitHub Pages publishing
├── app.html                        Separate early web prototype
├── version.json                    Version metadata
├── RECOVERY_REPORT.md              Recovery history and test records
└── README.md
```

The legacy `app.html` prototype is separate from the native trainer and
is not used by the website or interactive demo.

## Technical notes

- Pure Swift and AppKit; no embedded web view.
- `SecRandomCopyBytes` provides native random bytes.
- Rejection sampling avoids modulo bias in random index selection.
- Fisher–Yates shuffles generated characters.
- Constructive generation enforces required categories and avoidance rules.
- `TypingTextView` provides the restricted practice input.
- `NSSecureTextField` handles one-time own-password entry.
- Generated and custom passwords share the active-password installation path.
- Auto Layout supports resizing from 820 × 620.
- The included website uses vanilla HTML, CSS and JavaScript.

## Honest limits

Clipboard managers, clipboard history and system services may retain copies.

Clearing application buffers cannot guarantee forensic erasure from
swap, memory snapshots or crash dumps.

The browser demo cannot reproduce all native security properties.
JavaScript strings, browser extensions, password managers and operating
system services are outside the demo's direct control.

Passdrill is a training tool, not a replacement for a password manager
or a reliable password recovery strategy.

## History

**Version 1.1.2 · 2026-12-19**

See the [recovery report](RECOVERY_REPORT.md) for the original project
history, v1.1.0, v1.1.1 and v1.1.2 changes, test results and limits.

---

<div align="center">

**Remember it. Then let it go.**

[Website](https://sollama123.github.io/passdrill/) ·
[Interactive demo](https://sollama123.github.io/passdrill/#demo) ·
[Source](native/)

</div>
