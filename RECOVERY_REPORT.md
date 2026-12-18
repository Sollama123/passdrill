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
- Created and pushed a GitHub repository `Sollama123/passdrill` (public) at the user's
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
