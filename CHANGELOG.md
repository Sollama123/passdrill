# Changelog

## 2.0.0 (unreleased)

A rebuild around one job: getting a password into your memory.

### Changed
- New single-column window that follows light and dark mode.
- The drill is now four fixed steps: copy, fill the gaps, three in a row from memory, and one more after a minute. Two misses in a row bring some hints back.
- The universal build runs on Apple silicon and Intel, signed with the hardened runtime.

### Added
- Passphrases of 4 to 8 common words.
- A Caps Lock warning, dead-key support, and Command-I to have the visible password spelled by VoiceOver.
- macOS Secure Keyboard Entry while typing; the window asks to be left out of screen captures.
- Copies are marked as concealed for clipboard managers.

### Removed
- Difficulty presets and custom repetition counts, strict mode, auto-submit, unlimited practice, hint styles, custom symbol and exclusion fields, repeat-avoidance rules, PIN mode (untick everything but 0–9), display grouping and colouring, compact mode, always on top, keyboard-only mode, sounds and haptics.
- The in-browser demo and the old `app.html` prototype.

Your length, character types, symbol set, clipboard and idle-hide settings carry over. Other old preferences are left on disk, unused.

### Fixed
- Random passwords are now uniform over every password that contains each chosen character type, so the bit count is exact.
- The test harness no longer ships inside the app.

## 1.1.2 and earlier

See the [releases](https://github.com/macforgehq/passdrill/releases) and [RECOVERY_REPORT.md](RECOVERY_REPORT.md).
