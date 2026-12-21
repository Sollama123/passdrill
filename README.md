# Passdrill

A macOS app for learning a password by heart. Make one (or bring your own), type it while the hints fade, recall it from memory, and Passdrill forgets it. Offline and sandboxed. It is not a password manager.

[Website](https://sollama123.github.io/passdrill/) · [Releases](https://github.com/Sollama123/passdrill/releases) · [Changelog](CHANGELOG.md)

This branch of the code is 2.0. The latest stable download is [1.1.2](https://github.com/Sollama123/passdrill/releases/tag/v1.1.2), which looks and works differently.

## The drill

1. **Copy it.** The password is shown in parts. Type it twice.
2. **Fill the gaps.** More parts are hidden each round; type the whole password.
3. **From memory.** Three correct in a row. A peeked attempt does not count. Two misses in a row bring hints back.
4. **After a pause.** A minute later, recall it once more (you can skip this; the summary says so).

No progress is stored, so spaced repeats on later days are up to you. Storing anything that could check the password would put it at risk.

## Passwords

- Passphrase: 4 to 8 words from a list of about 2,200, a capital and a final digit (six words is about 69 bits).
- Random: 6 to 64 characters, at least one of each ticked type.
- Your own: up to 128 printable ASCII characters. No strength score is shown, because none would be honest.

## Privacy

The only entitlement is the app sandbox. Saved preferences are generator settings, the typing mask, and clipboard and idle timers. The password is never written to disk or logged; it is overwritten after use as far as Swift allows. The typing field has no undo or spell check and uses Secure Keyboard Entry. Copies are host-only, marked concealed and cleared on a timer. The window covers itself when inactive and sets `sharingType = .none`, which newer screen capture tools can ignore.

## Keys

| Key | Action |
|---|---|
| Return | Start, or check what you typed |
| ⌘⇧C | Copy (setup and step 1) |
| ⌘P | Peek or hide |
| ⌘I | Spell the visible password aloud |
| ⌘L | Stop and forget |

Clipboard and idle timers are in the Passdrill menu.

## Build and test

Needs macOS 12 or later and the Apple Command Line Tools.

```bash
bash native/test.sh     # logic and offscreen UI checks, shows no window
bash native/build.sh    # universal app in dist/
bash native/install.sh  # build, install to ~/Applications, open
```

`PASSDRILL_SHOTS=<dir> native/.build/tests` also writes screenshots of each screen.

The build is ad-hoc signed and not notarised, so macOS may ask you to allow it under System Settings, Privacy & Security.
