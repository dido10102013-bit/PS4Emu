# PS4Emu

A native iPhone/iPad app for managing a PlayStation 4 game library: import `.pkg`
files or extracted game folders, read their real metadata, browse covers, and
launch. Ships with `scripts/build-ipa.sh` and a GitHub Actions workflow that
produce an unsigned `.ipa` you can sideload.

## What works

- **PARAM.SFO parsing** — a full PSF reader (`Models/ParamSfo.swift`): magic,
  table offsets, per-entry `keyOffset`/`dataFormat`/`dataLength`/`dataOffset`,
  string (0x0004 / 0x0204) and UInt32 (0x0404) formats, with malformed files
  rejected by specific error rather than silently mangled.
- **PS4 package container parsing** — `Models/PkgReader.swift` reads the PKG
  header (`\x7fCNT`), the entry table and the content id by seeking, so a
  multi-gigabyte file is never loaded into memory.
- **Honest encrypted-entry handling** — a retail package encrypts its
  `PARAM.SFO`. The reader checks the entry's own magic and returns nothing rather
  than surfacing garbled metadata; the import then says so in plain language.
- **Library** — import from the Files picker or by copying into `Documents/Games`
  via the Files app, sort (recent / title / title id / size), rename, delete,
  cover art, total size.
- **Controllers** — DualShock 4, DualSense and Xbox pads through GameController,
  mapped one-to-one onto the PS4 button set, with connection status in the UI.
- **On-screen pad** — a full touch DualShock layout with two analogue sticks,
  writing into the same pad sample a physical controller does.

## What does not work

**The app does not play PS4 games.** That is the whole of what is missing, and it
is not a small piece: executing PS4 code needs an x86-64 → ARM64 interpreter/JIT,
a Vulkan or Metal GPU backend with a GCN shader recompiler, HLE implementations of
the PS4 system libraries, and AES handling for retail packages. That is what
`shadPS4` is, and it is not part of this repository.

`Models/EmulatorCore.swift` is the seam where one would go. The `EmulationCore`
protocol requires a core to state what it can do (`CoreCapabilities`) before it
boots, and `Models/StubCore.swift` is the implementation that ships: it walks the
boot stages a real core walks, stops at the first one it genuinely cannot do, and
names it. The boot screen shows that message instead of a fake frame.

## Building

Requires Xcode with an iOS 26 SDK.

```sh
# Simulator build
xcodebuild -project PS4Emu.xcodeproj -scheme PS4Emu \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

# Unit tests
xcodebuild test -project PS4Emu.xcodeproj -scheme PS4Emu \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PS4EmuTests

# Unsigned .ipa
scripts/build-ipa.sh
```

## Installing the .ipa on a device

The `.ipa` is unsigned; the sideloading tool applies the signature with your own
Apple ID.

1. Get the `.ipa` — run `scripts/build-ipa.sh` locally, or download it from the
   `PS4Emu-ipa` artifact of the **Build unsigned IPA** workflow in GitHub Actions.
2. Install it with [StikDebug](https://github.com/StikDebug/StikDebug),
   Sideloadly or AltStore.
3. Trust the developer certificate under Settings › General › VPN & Device
   Management on the device.

## Tests

`PS4EmuTests` builds PARAM.SFO and PKG fixtures byte by byte (`SfoFixture`,
`PkgFixture`) and asserts against the documented layouts, so the parsers are
checked against the format rather than against their own output. That includes the
case that matters most: an encrypted `PARAM.SFO` must yield no metadata.

## License and legal

Bring your own game files. This app contains no game data, no Sony code, no
system firmware and no decryption keys, and it neither supplies nor downloads any
of them.
