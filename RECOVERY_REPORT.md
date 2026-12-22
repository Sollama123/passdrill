# Passdrill — Recovery Report

Recovered from `~/Desktop/astra.txt` (an Arena chat export) on 2026-12-18.

## What the project is

**Passdrill** — a local-only password trainer, a sibling of Keyflux: generate strong
passwords, store them encrypted on your machine, and learn them by typing them in on a
spaced-repetition schedule. Built as a single self-contained `app.html`
(AES-256-GCM vault + PBKDF2-SHA256 600,000 iterations, Web Crypto, localStorage),
intended to later gain a native macOS WKWebView wrapper.

The transcript is a single assistant turn from `gpt-6.3-astra-medium` implementing the
**first two milestones (M0 + M1) only**, followed by a copy of the prompt and arena page
chrome. No later revisions or patches exist in the file.

## Recovered files

| File | Lines | Bytes | SHA-256 | Source in `astra.txt` |
| --- | ---: | ---: | --- | --- |
| `app.html` | 2716 | 60316 | `430aea81…f7332a8` | fenced `html` block, lines 89–2804 (1-based) |
| `version.json` | 14 | 479 | `b902fb81…d35df499` | fenced `json` block, lines 2810–2823 |
| `RECOVERY_REPORT.md` | — | — | — | written during recovery (not from the transcript) |

Extraction notes:
- The Arena copy indents every line by 4 spaces; that uniform indent was stripped from
  inside the code fences. Blank lines had no indent and were kept as-is.
- The transcript contained one `html` block and one `json` block as project content.
  Other fenced blocks were shell commands for setting up a dev environment and were
  **not** executed.
- The transcript also contains unrelated sidebar entries (other chats such as "Banish",
  a humanising-text report, an email address, terms/privacy footer). None of that was
  included.

## Integrity checks performed (static only — nothing was run)

- Exactly one `<script>` block in `app.html` (41,034 bytes). Extracted and
  `node --check` → **JS syntax OK**.
- `<style>`, `<body>`, `<html>` blocks are present and matched; document ends with
  `boot(); })(); </script></body></html>`.
- Every `$('…')` element lookup in JS has a matching `id="…"` in the HTML; no duplicate ids.
- No external URLs, `<link>`, `<img src>`, `fetch()`, or `href=` — the file is fully
  self-contained and offline, as designed.
- No truncation markers found (`TODO`, `FIXME`, `[...]`, "rest omitted", etc.).
- `version.json` parses as valid JSON; `APP_VERSION` in `app.html` = `1.0.0` matches it.

## Present in the recovered code (M0 + M1)

- Dark three-column UI, topbar, vault rail, daily card, inspector, dialogs for editor,
  settings, confirmation, restore, command palette, toast. First-run intro, passphrase
  gate (create / unlock / forgot). Encrypted vault envelope (`passdrill.vault.v1`) with
  AES-GCM, separate check record, PBKDF2 key derivation.
- Password generation: unbiased rejection sampling (`secureIndex`), at least one char
  per enabled class, policy (12–32 length, caps/digits/symbols/no-ambiguous/easy-to-type),
  entropy estimate, chunked preview, reveal toggle, reroll.
- Create / edit / delete (with typed confirmation), detail panel, reveal, copy with
  best-effort clipboard clearing, search + sort.
- Encrypted export / import (restore), settings (auto-lock, hidden lock, clipboard,
  daily budget), erase vault, idle + visibility auto-lock, command palette (⌘K),
  keyboard handling, `prefers-reduced-motion`, the data model and `dueToday()` queue.
- Deliberate placeholders: the practice stage says "Training engine arrives in
  milestone M2", `stageAction` and `dailyButton` are disabled.

## Missing (never produced in the transcript)

The assistant's response only contained the two files above. These were specified in the
prompt but are **not** in the conversation and were **not** fabricated:

| Missing | Notes |
| --- | --- |
| `app/main.swift` | native macOS WKWebView shell (M4) — temp/HTML env names `PASSDRDRILL_PORT`, `PASSDRDRILL_HTML`; port 8790 preference is recorded in the chat's decisions table |
| `app/build.sh`, `app/Info.plist`, `app/AppIcon.png` | build, bundle metadata, icon (M4) |
| `index.html`, `README.md`, `LICENSE` | landing page, docs, MIT licence (M5) |
| `docs/*.png`, `docs/demo.gif` | screenshots and demo capture (M5) |
| Playwright suites (`test_crypto.mjs`, `test_generate.mjs`, `test_practice.mjs`, `test_daily.mjs`, `test_native.mjs`) | planned; not written (and not run) |
| M2 practice engine, M3 daily sessions/streaks, M6 polish | not started — `STAGES`, `INTERVALS`, `dueToday()` and the `training` model exist as scaffolding only |

Also note: `version.json` lists features that the code does not yet implement (scheduled
typing practice, daily sessions/streaks) and its `url` / `download` links point to a
release that was never published. `version.json` is otherwise byte-faithful to the chat.

## Decisions recorded in the transcript (not yet applied to the code)

From the assistant's "Important engineering decisions" section:
- Prefer a **fixed port 8790** for native/local dev (changing ports changes the
  localStorage origin, making an existing vault look empty).
- AES-GCM check record uses an independent random IV prefixed to its ciphertext.
- Daily budget default 240 s (the recovered code already uses 240).
- `fails` stays a numeric counter; failure timestamps go in a separate history field.
- Generation uses unbiased rejection sampling with each enabled class represented.
- Clipboard clearing is best effort.
- Wrong-passphrase timing uses the full 600,000 iterations.
- The GitHub Pages build and the local app should not be treated as equally trusted.

The transcript's milestone table: M0 and M1 "initial code written"; M2 next; M3–M6
pending; tests not run; repo not created; macOS install not performed.

## What was done at recovery time

- Created this folder, `~/Desktop/passdrill/`, and wrote the two recovered files.
  Nothing was overwritten (no existing `passdrill` folder on Desktop).
- Did **not** execute the recovered app, did not run any command embedded in the
  transcript, did not install dependencies.
- Packaged `~/Desktop/passdrill.zip` with `app.html`, `version.json`, and this report
  (no secrets; the transcript itself is not included).
- Opened the folder in Finder.
- Created and pushed a GitHub repository `macforgehq/passdrill` (public) at the user's
  request, with these three files only.

## Build instructions

No build step exists yet — `app.html` is the whole app.

- **Browser (simplest):** open `app.html` directly. Web Crypto and persistent local
  storage on `file://` depend on the browser; for consistent behaviour serve it:

  ```bash
  cd ~/Desktop/passdrill
  python3 -m http.server 8790 --bind 127.0.0.1
  # http://127.0.0.1:8790/app.html
  ```

  Keep the origin (port) stable — the vault lives in `localStorage['passdrill.vault.v1']`
  keyed to that origin.
- **Native macOS app:** not recoverable from the transcript. When it is written
  (`app/main.swift`, `app/build.sh`, `app/Info.plist`, `app/AppIcon.png`), the planned
  flow is `bash app/build.sh` → `dist/Passdrill.app` → copy to `/Applications`
  (moving any old copy to `~/.Trash` first).
- **Syntax check** (the only check available now): extract the single inline script and
  run `node --check`. A working one-liner:

  ```bash
  python3 - <<'PY'
  import re, pathlib
  s = pathlib.Path('app.html').read_text()
  pathlib.Path('/tmp/app_extract.js').write_text(re.findall(r'<script>(.*?)</script>', s, re.S)[0])
  PY
  node --check /tmp/app_extract.js
  ```

## Launch instructions

1. Serve the folder on `http://127.0.0.1:8790` (command above) or double-click `app.html`
   and accept that Web Crypto/storage behaviour on `file://` varies.
2. First run: the 3-step intro appears, then set a master passphrase (min 8 chars) —
   **there is no recovery**, a forgotten passphrase means the vault is gone.
3. Create a password (＋ New password), choose its policy, save.
4. The practice stage is a placeholder in this recovery (M2 pending); the daily card and
   "Start practice" button are disabled. Use disposable test passwords only.

---

## Addendum — native Swift app added 2026-12-18

The owner supplied a self-contained install script for a **native AppKit/Swift**
Passdrill app, now kept at `native/install.sh` (the same script that was run; it
embeds `main.swift`, `Info.plist` and an entitlements plist and builds with
`swiftc` + `codesign` ad-hoc). Running it installed **`~/Applications/Passdrill.app`**
(bundle id `com.sollama123.passdrill`, version 1.0.0, ad-hoc signed, sandboxed) and
launched it. Existing copies would be moved to `~/.Trash`.

This native app is a **different implementation** from `app.html` above and not a
recovery from the transcript:

- It lives in its own window (760×650, dark AppKit UI), generates a password with
  `SecRandomCopyBytes` (5 policy presets, 10–32 chars, entropy estimate), offers
  Copy (host-only pasteboard, clears after 20 s) and Reveal.
- Training is in-memory only: type the password correctly **twice while visible**,
  then **three times from memory** (5 progress dots); revealing or copying during
  the memory phase resets its progress; completing the training erases the password
  ("Password forgotten · No history saved"). `⌘L` / "Forget now" wipes it at any
  time; leaving the app shows a privacy cover.
- It does **not** persist passwords, does not have vaults, master passphrase, streaks
  or spaced repetition — those exist only in the `app.html` implementation. The two
  are separate apps sharing a name.

Build + install (from this folder): `bash native/install.sh`.

---

## Addendum — Passdrill 1.1.0 (2026-12-18)

The native Swift/AppKit app in `native/` was updated to **1.1.0** (bundle id
`com.sollama123.passdrill`, `LSMinimumSystemVersion` 12.0, sandbox-only entitlement,
ad-hoc signed). `app.html` is untouched and remains a separate implementation.

Source layout:

| File | Purpose |
| --- | --- |
| `native/PasswordPolicy.swift` | policy model, validation messages, character groups, entropy helpers |
| `native/PasswordGenerator.swift` | `SecRandomCopyBytes` + unbiased rejection sampling |
| `native/TrainingEngine.swift` | visible/memory goals, hints/reveals, streaks, stats |
| `native/Settings.swift` | the only `UserDefaults` code (non-sensitive preference allowlist) |
| `native/Views.swift` | shared card/button/label/typing views |
| `native/main.swift` | AppKit UI, menus, clipboard, privacy cover, env-gated UI self-test harness |
| `native/Tests/main.swift` | logic + static tests (no window server needed) |
| `native/build.sh`, `native/install.sh`, `native/Info.plist`, `native/Passdrill.entitlements` | build, sign, install |

Build + install: `bash native/install.sh` (runs `native/build.sh` → `dist/Passdrill.app`,
verifies `codesign --verify --strict`, moves any previous `~/Applications/Passdrill.app`
to `~/.Trash`, installs with `ditto`, opens). Build alone: `./native/build.sh`.

### What changed in 1.1.0

- **Generator:** 6–64 characters, length presets, category checkboxes, exclude
  ambiguous/similar characters, custom special characters and excluded characters (kept
  in memory only, never persisted), easy typing, numbers only, avoid repeated /
  consecutive characters, live entropy meter and strength label.
- **Training:** presets Quick/Normal/Focused/Intensive/Extreme + custom goals (visible
  0–50, memory 1–100); options (reset on mistake, allow backspace, auto-submit, hide
  after visible, mask typed, show mistakes, sound, haptics, auto-forget, strict mode,
  unlimited practice, ask before forgetting, confirm before replacing, keyboard only);
  six hint styles and timed reveals. Hints and reveals never earn blind repetitions.
- **Display:** **continuous password display is the default — no spaces between
  characters.** Grouping into sets of 3/4/6 remains available in the Display menu and
  Settings. Color coding, larger password text, resizable Auto Layout window with an
  820×620 minimum, compact mode, always on top.
- **Clipboard:** timeout 10/20/30/60/120 s, host-only pasteboard, countdown label, clears
  only Passdrill's own copy, Copy button feedback.
- **Completion:** "You've got it." card with stats, auto-forget or ask-before-forgetting,
  Keep practicing / Forget password, Generate another; replacement confirmation.
- **Privacy:** no network APIs, no file writes, no logging in app code; passwords and
  attempts live in memory only; scrub on forget/completion/replacement/close/terminate;
  reveal timers are serial-guarded; privacy cover on resign-active.
- **Menus/shortcuts:** ⌘N, ⌘R, ⌘⇧C, ⌘⇧H, ⌘⇧R, ⌘L, ⌘,, ⌘0, Hide/Quit, Esc handling.
- **Persistence:** only the explicit non-sensitive preference allowlist is stored;
  `customSymbols` and `excludedCharacters` are never written to `UserDefaults`.

### Verification run on 2026-12-18

- **Logic/static suite — 45/45 passed** (`LOGIC SUMMARY passed=45 failed=0`):
  `cd native && swiftc -swift-version 5 -O PasswordPolicy.swift PasswordGenerator.swift TrainingEngine.swift Settings.swift Tests/main.swift -o Tests/.build/passdrill_tests && ./Tests/.build/passdrill_tests "$(pwd)"`.
  Covers the planned 1–17 generation, 18–33 training and 34–45 security checks.
- **Automated UI harness — 195/195 checks passed** (`UITEST SUMMARY passed=195 failed=0`,
  exit 0): `PASS_DRILL_UITEST=1 dist/Passdrill.app/Contents/MacOS/Passdrill`. Drives the
  real app: launch state, input protection (paste/copy/cut/drop/context menu rejected),
  generator controls, training flows with hints/reveals/inactivity, strict mode,
  auto-submit, completion ask flow, clipboard expiry, replacement flow, display options,
  window minimum and wrapping, accessibility labels, menus/shortcuts, settings window,
  `UserDefaults` audit and privacy cover. Interface items 46–50 plus end-to-end versions
  of earlier items are covered here.
- **Build/signing:** `codesign --verify --strict` passes; entitlements contain only
  `com.apple.security.app-sandbox`; `Info.plist` version 1.1.0, minimum macOS 12.0;
  linked libraries limited to AppKit/Cocoa/Foundation/Security/QuartzCore/CoreGraphics
  and Swift/system runtime libraries.
- **Install:** `~/Applications/Passdrill.app` (v1.0.0 and the previous v1.1.0 draft were
  moved to `~/.Trash`), launched, running process confirmed, `osascript ... get version`
  → `1.1.0`.

### Known limits

- Passdrill cannot remove copies kept by clipboard managers/history utilities or system
  pasteboard services; clearing its own copy is best effort.
- Forgetting zeroes/removes buffers, timers, labels and undo actions, but Swift/AppKit
  offer no guarantee of forensic erasure of every copy (swap, crash dumps, etc.).
- Custom special characters, excluded characters, passwords, attempts, clipboard contents
  and practice progress are session-only and reset on relaunch.
- The UI self-test harness is compiled in but inert unless `PASS_DRILL_UITEST=1`; it
  prints only `UITEST PASS/FAIL/NOTE/SUMMARY` lines and never passwords.
- Hardware feel (haptics), audible sound, VoiceOver speech output and third-party
  clipboard managers were not tested.
- Ad-hoc signed only (no Developer ID / notarization); distribution to other Macs needs
  proper signing and notarization. No GitHub release asset was uploaded; the `download`
  URL in `version.json` keeps the repository's existing v1.x pattern.

---

## Addendum — Passdrill 1.1.1 (2026-12-18): use your own password

### What changed

- The generator card has a new **"Use my own password…"** button. It opens a secure
  entry overlay (`NSSecureTextField`) where a password can be typed or pasted.
- Validation (in `PasswordPolicy.swift`, `CustomPassword`): any non-empty printable ASCII
  text (code points 32–126; letters, digits, symbols and spaces) up to **128
  characters**. Leading/trailing spaces are preserved as part of the password.
  Messages: `Enter the password you want to practice.`,
  `Use printable ASCII characters only (letters, numbers, symbols and spaces).`,
  `Use 128 characters or fewer.`
- **Start practicing** (or Return in the field) installs the own password as the active
  password with the current training goals/options, exactly like a generated one
  (`installActivePassword(bytes:policy:focus:)` is now shared by both paths;
  `activePolicy = nil` for own passwords). Generator settings are untouched, and
  Generate/Reroll afterwards returns to generated passwords as before.
- Replacement respects confirm-before-replacing: if the current password has been
  practiced or copied, the existing confirmation overlay is brought above the entry
  overlay. Cancel returns to the entry field with the typed text intact; Replace installs
  the own password. An unpracticed/unused password is replaced immediately.
- Escape (or Cancel) closes the entry, clears the field and returns focus to typing.
  Return/Escape inside the secure field are routed through the text-field delegate.
- Privacy: the entry is never written to `UserDefaults` or disk and never logged. The
  secure field, message and overlay are cleared/hidden on submit, cancel, Escape,
  replacement, window close/terminate and inside `scrubSecrets()`/`wipeSecretState()`.
  The privacy cover is re-ordered above all overlays when the app resigns active.
  The practice typing input remains a custom `NSTextView` that rejects
  paste/drop/copy/cut/context menus; `NSSecureTextField` is used only for this one-time
  entry overlay (the static test now scopes its no-secure-field assertion to the typing
  input section).
- Password display accessibility labels were changed from "Generated password…" to
  "Password, visible/hidden". Version bumped to **1.1.1** in `Info.plist` and
  `version.json`.

### Verification on the final 1.1.1 build

- **Logic/static suite — 48/48 passed** (`LOGIC SUMMARY passed=48 failed=0`), adding
  `custom 1–3` (empty/whitespace rejection, printable ASCII + 128 limit + space
  preservation, memory-only/scrubbed/confirmation static checks).
- **Automated UI harness — 222/222 checks passed** (`UITEST SUMMARY passed=222 failed=0`,
  exit 0), adding `custom 1–12`: overlay open/clear, secure field first responder,
  validation messages, own-password install (spaces included), no clipboard copy,
  visible+memory completion and auto-forget, confirmation flow with Cancel/Replace and
  z-ordering, unpracticed immediate replacement, Escape cancel, generate-after-own,
  privacy-cover ordering, close-window scrubbing, UserDefaults absence of own passwords,
  and Return/Escape via the field delegate.
- **Build/signing:** `codesign --verify --strict` passes; sandbox-only entitlement;
  version 1.1.1, minimum macOS 12.0; installed to `~/Applications/Passdrill.app` and
  launched.

### Known limits (in addition to 1.1.0)

- Own passwords are restricted to printable ASCII (32–126) so the byte-based training
  engine and character counts stay exact; Unicode passwords and tabs/newlines are
  rejected with a clear message.
- The secure entry field deliberately allows normal paste so a password can be brought
  in from a password manager; the practice typing field still rejects all paste/drop.
- As with generated passwords, clipboard clearing and in-memory scrubbing are
  best-effort; Passdrill cannot control clipboard managers or forensic copies.

## Addendum — Passdrill 1.1.2 (2026-12-19): correctness and test-isolation release

An independent read-only code/QA audit of v1.1.1 (20 findings: 19 confirmed from
source, 1 likely runtime-dependent) identified interaction defects that the existing
isolated tests did not cover. All were reproduced in source and addressed here; no
accepted limitation was reclassified. Versions bumped to **1.1.2** in `Info.plist`,
`version.json`, the site and README; the date is 2026-12-19.

### Fixes

- **Training state (PD-003, PD-004, PD-008)** — Goal-credited repetitions are now
  `min(earned, goal)` per category; `remaining` is the sum of independent shortfalls,
  so lowering goals never shows 100% while memory reps are still due. `updateGoals`
  and option changes reconcile completion, and both native and browser controllers
  complete immediately when goals are lowered to earned values or unlimited practice
  is switched off after the goal. Any user-requested hidden → visible Reveal now
  records assistance, including during early hidden practice before the visible goal.
- **Typing and auto-submit (PD-001, PD-002, PD-009, PD-010, PD-014)** — A wrong
  attempt clears whenever effective backspace is unavailable (strict mode or Allow
  backspace off), so the append-only field cannot strand a wrong entry. Auto-submit
  fires only when an insertion lands exactly on the target length; a revision flag
  ignores Return after an unchanged automatic attempt, and overlength typing or
  deletion never creates extra attempts (both Swift and JS). Timed reveals end when
  the own-password or confirmation overlay opens, and the expiry callback only
  refocuses typing when no overlay/cover/completion is present. Non-ASCII practice
  input is filtered with an explicit ASCII-only message instead of contradictory
  byte/character counts.
- **Generator controls and validation (PD-005, PD-006, PD-011, PD-012)** — Native
  checkbox changes only alter the symbol preset when the custom-symbols checkbox is
  the sender; selected presets survive unrelated toggles. The browser derives
  checkbox state and custom-box visibility from the single `symbolPreset` source,
  syncs both directions, and disables symbol controls when symbols are unavailable.
  All native generation buttons (including password-card Reroll and Generate
  another) follow validation. The custom-symbol validation message appears only when
  the filtered custom-symbol group is actually empty, on both platforms.
- **Clipboard, browser copy and contrast (PD-013, PD-016, PD-019)** — Clipboard expiry
  now derives from the original copy timestamp, so shortening a timeout can clear an
  aged copy immediately and extending it preserves elapsed time. Grouped browser
  passwords use CSS group margins instead of literal spaces, so selecting the
  displayed password copies the real password (including any real spaces). Native
  small instructional/symbol/placeholder labels use `Palette.muted` rather than the
  low-contrast `Palette.subtle`; the palette values are unchanged.
- **Test harness and self-tests (PD-007, PD-017, PD-018)** — The native UI harness
  now snapshots the exact persistent domain, disables frame autosave before resizing,
  starts from deterministic default settings/window state, and restores the original
  domain, window frame, in-memory settings/policy, and pasteboard at exit (pasteboard
  restore is skipped if another app changed it after the harness finished). Lifecycle
  saves are suppressed during cleanup. Native logic test sample generation records
  failures and uses a sentinel rather than silently dropping samples, with explicit
  sample-count assertions. The logic suite adds regression checks for goal lowering,
  completion reconciliation, custom-symbol messaging and instructional-label color.
- **Metadata (PD-020)** — `version.json` now states that own passwords are removed on
  Forget, Finish, replacement, close or automatic completion, and are retained after
  completion when Ask before forgetting is on or automatic forgetting is off.

### Verification on the final 1.1.2 build

- **Logic/static suite — 52/52 passed** (`LOGIC SUMMARY passed=52 failed=0`).
- **Automated UI harness — 246/246 checks passed** (`UITEST SUMMARY passed=246 failed=0`,
  exit 0), including new regression checks for disabled-backspace recovery, wrong
  auto-submit + Return, overlength typing/deletion, corrected auto-submit, early
  persistent reveal, timed reveal vs own-password focus, symbol preset persistence,
  goal-change completion/credited progress, leaving unlimited practice, clipboard
  timeout aging, strict-mode option disabling, non-ASCII typing input and all
  generation controls.
- **Harness isolation check:** pre-populated the real preference domain with custom
  values, an extra non-sensitive key and a valid frame; ran the harness; the exported
  domain matched byte-for-byte afterward (then the original test-machine domain was
  restored).
- **Browser logic self-tests — 62/62 passed** (`?selftest=1`; banner
  `62/62 logic checks passed · 0 failed`).
- **Browser interactive checks (Chromium/Playwright, local static server):**
  custom-symbol checkbox ↔ preset round trip and disabled symbol controls; grouped
  selection equals the raw password with CSS spacing intact; auto-submit wrong + Enter
  does not double-count, extra typing/deletion does not re-submit and a corrected
  entry auto-submits once; Allow-backspace-off clears a wrong attempt; early blind
  memory rep → Reveal resets credit → assisted attempt earns nothing; Focused→Quick
  goal reduction shows `2 / 5`, `40%`, 3 remaining; lowering a custom memory goal to
  earned reps opens the completion card with stats and removes the password; leaving
  unlimited practice completes; valid custom symbols with excluded lowercase reports
  the generic empty-category message while excluding the custom symbols blames them.
- **Build/signing:** `build.sh` compiles and ad-hoc signs; `codesign --verify --strict`
  passes; sandbox-only entitlement; version 1.1.2, minimum macOS 12.0.

### Known limits

Unchanged from 1.1.1 (clipboard managers, best-effort memory scrubbing, JavaScript
string zeroization, ad-hoc signing, ASCII-only own passwords, non-persisted custom
symbol/exclusion text, no LICENSE/release asset, legacy `app.html` out of scope).
The audit's only runtime-dependent finding (timed reveal vs own-password focus, PD-009)
is covered by ending the reveal on overlay open plus the overlay-aware focus guard and
a new automated harness check.

## Addendum — Passdrill 1.1.2 website, docs and release upgrade (2026-12-19)

This addendum covers the website/documentation/release upgrade around the frozen
1.1.2 native build. The application version stays **1.1.2**; no native Swift
source changed in this upgrade.

### What changed

- **Website:** `index.html` and `assets/site.css` now include a release strip, a
  hero download CTA, a `#release` section with four verification metrics and six
  audit-fix cards, a nine-row native-vs-browser comparison table (`#compare`), an
  eight-question FAQ, a download card with the real SHA-256 checksum and copy
  buttons, and an upgraded nav/footer. Open Graph and Twitter-card metadata point
  to the new 1200×630 `assets/og-card.png`.
- **Site script:** `assets/site.js` adds copy-to-clipboard buttons (with selection
  fallback) and nav scrollspy using `IntersectionObserver`. It has no storage,
  network, analytics or demo state; the site still sends only same-origin static
  requests and keeps `connect-src 'none'`.
- **README and metadata:** download instructions, arm64/notarization caveats,
  release links, updated structure/test notes and the new checksum. `version.json`
  now carries the release-notes URL, SHA-256, byte size and platform note.
- **First real downloadable release:** the GitHub release
  [`v1.1.2`](https://github.com/macforgehq/passdrill/releases/tag/v1.1.2) now
  carries:
  - `Passdrill.zip` — 265,935 bytes, SHA-256
    `5d9523cf160a99248a7845533a37a8df5b49ffad966fa0c833a765c6f28da16f`.
    This is the frozen ad-hoc signed build of the v1.1.2 source (not notarized).
    **It is Apple silicon (arm64) only, macOS 12+**; Intel Macs build from source.
  - `SHA256SUMS.txt` — checksum for the zip.
  - `passdrill-code.pdf`, `passdrill-project-overview.pdf` and
    `passdrill-bug-hunt-prompt.pdf` — review documents generated from the release
    commit (code PDF covers the 18 non-legacy text source files; the binary
    social card is excluded and noted in its scope notes).

### Verification run on 2026-12-19

- **Local static server + headless Chromium (CDP), 63/63 checks passed:** desktop
  1440px DOM/accessibility audit (single H1, no duplicate IDs, no heading-level
  skips, 37 labelled controls, alt text, anchor targets, 3 copy buttons, 8 FAQ
  items, 9 comparison rows, OG/Twitter/CSP/checksum metadata); scrollspy highlights
  all four nav sections; FAQ opens and closes; all three copy buttons write the
  exact expected text through the clipboard API and show/revert feedback, and the
  rejected-clipboard fallback selects the commands with “Press ⌘C”; live-demo
  completion (Quick 2 visible + 3 memory, stats, auto-forget), Generate another,
  own-password validation/install, Ask-before-forgetting completion, Keep
  practicing, manual Forget; no console errors, exceptions, failed requests or
  external requests; selftest banner **“62/62 logic checks passed · 0 failed”**;
  mobile 375px and 320px with no horizontal overflow, stacked comparison cards
  with data labels, single-column FAQ and contained download card. Only
  `/`, `assets/site.css`, `assets/demo.js`, `assets/site.js` and
  `assets/favicon.svg` were requested (the OG card is metadata only).
- **Published site and release:** after pushing the upgrade, the live Pages site
  serves the new sections and `assets/site.js` / `assets/og-card.png`; the live
  `?selftest=1` banner reports **62/62 logic checks passed · 0 failed**; the
  release download URL resolves to the 265,935-byte zip with the SHA-256 above.
- **Native test counts unchanged:** logic/static **52/52**, automated UI harness
  **246/246** were recorded on the v1.1.2 native build and were not re-run for
  this website-only upgrade (no native source changed).

### Known limits (updates)

- The release zip is **arm64-only, ad-hoc signed and not notarized**. There is no
  universal/Intel binary or notarized distribution yet; build from source on Intel
  Macs. The repository still has no LICENSE file.
- The previous “no release asset exists” limitation is resolved by the v1.1.2
  release above. The legacy `app.html` remains untouched and out of scope.
