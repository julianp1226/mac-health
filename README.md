# Mac Health

<img src="AppIcon.png" width="96" alt="Mac Health icon">

A menu bar app that shows the health of your Mac.

## What it shows

| Section | Readings |
|---|---|
| Processor | Load, top apps |
| Memory | Used, pressure, swap, top apps |
| Temperature | Chip, battery and drive |
| Battery | Charge, time remaining, maximum capacity, measured capacity, charge cycles, condition |
| Storage | Used and free space, drive self-check, largest folders on request |
| Security | FileVault, System Integrity Protection, Gatekeeper, firewall |
| Upkeep | macOS version, pending updates, time since restart, Time Machine |
| Network | Wi-Fi signal, link speed, internet round trip |

Temperatures come from an undocumented IOKit interface on Apple Silicon, so they may disappear in a future macOS; the card hides itself if the sensors can't be read.

The menu bar icon changes when something needs attention. An Ask box answers questions about the readings with Apple's on-device model.

## Requirements

- macOS 26 or later
- Xcode Command Line Tools (`xcode-select --install`); Xcode itself is not needed
- Apple Intelligence, for the Ask box only

## Build

```bash
./build.sh install
```

This builds the app, copies it to `/Applications/Mac Health.app` and launches it. `./build.sh` on its own builds to `.build/app/MacHealth.app`.

The app is signed ad hoc, so macOS asks again for folder access after each rebuild.

## Privacy

All readings come from the Mac itself and stay on it. The only network traffic is three pings to `1.1.1.1` while the popover is open, to measure round-trip time. The Ask box runs on device.

One battery and disk reading per day is saved to `~/Library/Application Support/MacHealth/history.json`.

## Command-line flags

Run the binary inside the app bundle with:

| Flag | Effect |
|---|---|
| `--dump` | Print every reading and exit |
| `--ask "question"` | Answer one question with the on-device model and exit. Add `--show-prompt` to print the prompt |
| `--snapshot out.png` | Draw the dashboard to an image and exit. Add `--dark` for dark mode, `--detail` to expand every finding |
| `--open` | Launch with the popover open |

## Icon

`Tools/make-icon.swift` draws `AppIcon.png`:

```bash
swiftc Tools/make-icon.swift -o make-icon && ./make-icon AppIcon.png
```

## License

MIT
