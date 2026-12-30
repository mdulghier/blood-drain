<img src="assets/icon.svg" width="112" height="112" alt="The Blood Drain icon: a phone filled with blood that runs out at the bottom">

# Blood Drain

A native macOS application for transferring files between a USB-connected Android device and a Mac — written entirely in **Blood** (`v0.0.26`, zero custom C/Objective-C source files). It calls three things that are not Blood: `libusb-1.0` for USB, Apple's frameworks for windows, photos and video, and the tools that ship with macOS (`curl`, `openssl`, `ditto`, `codesign`) for updates.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/library-dark.webp">
  <img src="assets/screenshots/library-light.webp" alt="The photo grid of a connected phone, with two files selected and ready to copy to the Mac">
</picture>

<table>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/connect-dark.webp">
        <img src="assets/screenshots/connect-light.webp" alt="The start screen, with three steps for connecting a phone over USB">
      </picture>
      <br><b>Plug in</b><br>Connect the phone and Blood Drain carries on by itself.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/drain-dark.webp">
        <img src="assets/screenshots/drain-light.webp" alt="The Drain sheet at 58 percent, with transfer speed and time left">
      </picture>
      <br><b>Drain</b><br>The phone empties like a glass as files land on the Mac.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/receipt-dark.webp">
        <img src="assets/screenshots/receipt-light.webp" alt="The receipt after a drain, with buttons to show the files in Finder or free up space">
      </picture>
      <br><b>Receipt</b><br>See what arrived, then free up space on the phone if you want to.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/palette-dark.webp">
        <img src="assets/screenshots/palette-light.webp" alt="The command palette, listing actions with their keyboard shortcuts">
      </picture>
      <br><b><kbd>⌘</kbd> <kbd>K</kbd> palette</b><br>Every action and every file, from the keyboard.
    </td>
  </tr>
</table>

<sub>Shown with the built-in demo phone.</sub>

## Highlights

- **Pure-Blood PTP/MTP 1.1 Stack** (`pkg/ptp`, `pkg/mtp`) — Full USB Bulk-Only container framing, UTF-16LE surrogate-pair codec, 64-bit `ObjectSize` (`0xDC04`) + `0xFFFFFFFF` sentinel streaming for 4 GiB+ videos, explicit macOS outbound ZLP handling, split 12-byte header support, stall recovery (`ClearHalt`), and whole folders listed one property at a time through `GetObjectPropList`, with automatic fallback to `GetObjectInfo` for each file. A library of 4,000 files is read in about four seconds. A Drain leaves videos of 4 GB and more alone; they are copied by selecting them.
- **`libusb-1.0` Transport, Bound from Blood** (`pkg/usb`) — Direct `shareable extern service` bindings to `libusb-1.0` with zero custom `.c` files. Finds phones by their MTP Still Image interface (`06/01/01`) and tells a phone that is only charging from one that another app holds. Before opening a phone it ends macOS's `ptpcamerad`, which otherwise claims every phone first; Image Capture and Photos start it again when they need it. The library can also recognise named MTP and MS OS Descriptor (`MSFT100`) interfaces, but the app does not use that yet.
- **Trust-First Atomic Transfers & Import Journal** (`pkg/transfer`) — Streams through exclusive `.blood-drain-*.part` temporary files (`OpenHow.CreateNew`), computes incremental IEEE CRC-32 + FNV-1a digests, flushes/checks close before atomic rename, persists a per-device JSON import journal, and "Free up space" only removes a file from the phone after re-hashing the Mac copy and checking that the phone still reports the same name, size and time (hard-refusing reserved handle `0xFFFFFFFF`). "Delete from phone" is a separate command that asks first and checks nothing. A copy that is interrupted starts that file again; files that already arrived are skipped.
- **Native Metal GPU UI** (`app`) — Built with Blood's first-party `ui`, `ui.app`, `ui.desktop`, `motion`, `image`, and `fuzzy` packages:
  - One action bar along the bottom that always offers the next step: drain what is new, copy the selection, follow a transfer, or act on its receipt
  - A Drain sheet that carries one job from review, through live progress, to the receipt, with the phone drawn as a glass that empties as files land
  - `⌘,` opens Settings: where Drain and Folder backup each keep their files, what happens when a name is taken, and the appearance. Drain copies what it has not copied before; Folder backup keeps its own copy of the phone's folders, and neither counts what the other has copied
  - `⌘K` palette for every action and every file, with fuzzy matching; arrow keys, `⇧` to extend, `Return` for the main action, `Space` for a preview, `⌘I` for details, `⌘1`–`⌘7` for the library, Finder-style clicks and context menus
  - Justified photo grid grouped by day or month, and a list view. Both declare only the rows near the viewport, load what is on screen first, and release distant ones. Thumbnails are cached in `~/Library/Caches/com.blooddrain.app`, because a phone needs about a tenth of a second for each
  - Full-window preview: photos decoded by macOS at the size of the window, including HEIC, AVIF and common RAW formats, and videos (MP4, MOV, 3GP) streamed from the phone without copying them first (`pkg/media` calls ImageIO and AVFoundation directly from Blood; a server on the loopback address turns the player's requests into partial reads over USB)
  - Dark and light appearance over native window glass, plus macOS pickers, Finder reveal, dock progress badge and notifications
- **Interactive Demo Phone & Fault-Injection Lab** (`pkg/demo`) — Wire-level virtual Pixel 10 Pro responder speaking real binary PTP/MTP containers so you can test the full UX (including a simulated USB disconnect in the middle of a transfer, and picking it up again afterwards) even without a physical Android device attached.

## Prerequisites (macOS arm64)

- [Blood](https://github.com/anomalyco/blood) `v0.0.26`
- `libusb` (`brew install libusb`)
- Xcode Command Line Tools 16.3+, or Xcode 26+ to bundle the app with its icon

## Build & Run

```sh
blood check
blood test
blood build blood_drain.main -o ./blood-drain

# Launch with live USB auto-detection (plus "Try Demo Phone" button)
./blood-drain

# Launch directly into Demo Phone mode
./blood-drain --demo

# Render a Retina 2x offscreen Metal screenshot (see --help for every screen)
./blood-drain --headless-render shot.png --screen grid --size 1140x740 --light
```

## Releases & Updates

Every push to `main` runs the tests, builds the app and publishes it as GitHub release `v1.0.<run>` (`.github/workflows/release.yml`). Installed releases check for a newer one shortly after launch and every six hours. They download it in the background and swap it in when the app quits, or right away through "Restart to update".

- Each release has a `latest.json` signed with the `UPDATE_PRIVATE_KEY` repository secret. The app checks it against `release/update-public.pem`, which ships inside the bundle. **If that key is lost, installed apps can no longer update** and have to be downloaded again.
- The app reads releases without signing in, so the repository has to be public.
- Bundles made with `scripts/bundle-macos.sh` never update themselves.
- Releases are not notarized. After the first download, allow the app under System Settings > Privacy & Security, and move it to Applications. Updates do not ask again.

## Workspace Layout

```text
pkg/ptp/       PTP/MTP 1.1 binary containers, UTF-16LE, framing, BulkPipe service
pkg/usb/       Pure-Blood libusb-1.0 FFI, Android/MTP discovery, UsbPipe layer
pkg/mtp/       MTP 1.1 session, capability negotiation, datasets, streaming ops
pkg/demo/      Wire-level virtual Android responder, procedural JPEG thumbs, fault lab
pkg/transfer/  Atomic exclusive-temp transfers, CRC32+FNV64 verification, JSON journal
pkg/media/     Photo decoding, video playback and video stills through ImageIO and AVFoundation
app/           Native macOS Metal GUI, dedicated USB worker thread, ui.desktop hooks
```
