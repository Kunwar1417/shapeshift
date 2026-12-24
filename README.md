<div align="center">

<img src="docs/images/icon.png" width="112" alt="Shapeshift icon: a white ghost peeling at one corner">

# Shapeshift

**Convert files in the blink of an eye.**

Select a file, press ⌥Space and pick a format. Free, private and works offline.

If you like it, leave me a ⭐ at the top of this page. It'll make my day :)<br>Made by [@the_ecomjet](https://www.instagram.com/the_ecomjet/)

[See the page](https://kunwar1417.github.io/shapeshift/) · [Install](#install) · [Formats](#what-it-converts)

<img src="docs/images/wheel-image.png" width="520" alt="The Shapeshift wheel open on a JPG, with PNG highlighted and four size choices around it">

</div>

## Why you might like it

- **It stays on your Mac.** No uploads, accounts or tracking. The app makes no network calls, and you can check the code.
- **Your originals are safe.** Converted files are saved as new files beside them, and Undo moves those to the Trash.
- **It's quick.** No website, no window, no export dialog.
- **It does batches.** Select several files and convert them together, or merge images into one PDF.

## Install

You need **macOS 26 or later**. It has been built and tested on Apple Silicon (M1 or later).

**1. Get Apple's free Command Line Tools.** Skip this if you already have them. It's a large download.

```sh
xcode-select --install
```

**2. Download, build and open Shapeshift.**

```sh
git clone https://github.com/Kunwar1417/shapeshift.git
cd shapeshift
scripts/install.sh
```

The script checks your Mac, builds the app, copies it to Applications and opens it. Look for the ghost in your menu bar.

**3. Try it.** Select a file in Finder and press **⌥Space** (Option + Space). The first time, macOS asks whether Shapeshift can control Finder. Click **Allow**: that's how it sees which files you selected.

If it works for you, a ⭐ at the top of this page helps other people find it.

## How to use it

| To do this | Do this |
|---|---|
| Open the wheel | Select files in Finder, press **⌥Space** |
| Convert | Click a format, or hold ⌥Space, move to it and let go |
| Pick a size or quality | Move out to the second ring |
| Use the keyboard | Arrow keys or 1–9, then Return |
| Cancel | Esc, or click the center |
| Undo | Menu bar ghost → **Undo Last Conversion** |

## What it converts

| From | To |
|---|---|
| JPG, PNG, HEIC, TIFF, GIF, BMP, WebP, AVIF | JPG, PNG, HEIC, AVIF, TIFF, GIF, BMP, PDF |
| Several images | All of the above, or one combined PDF |
| PDF | PNG or JPG pages, text, RTF, a smaller PDF |
| Word, RTF, ODT, HTML, text | PDF, Word, RTF, HTML, text, ODT |
| Markdown | PDF, HTML, Word, RTF |

The wheel only shows formats your Mac can write. It can open WebP but not save to it. There is no audio or video conversion.

## If something goes wrong

- **⌥Space does nothing.** Another app may be using it. Choose a different shortcut from the ghost menu → **Settings**.
- **"Allow access to Finder".** Turn on Finder for Shapeshift in System Settings › Privacy & Security › Automation.
- **The build fails.** Update the Command Line Tools in System Settings › General › Software Update, then run `scripts/install.sh` again.
- **Still stuck?** [Open an issue](https://github.com/Kunwar1417/shapeshift/issues). There's a log at `~/Library/Logs/Shapeshift.log`. It includes the names of files you selected, so read it before you share it.

**Update:** run `git pull && scripts/install.sh` in the `shapeshift` folder. macOS may ask for permissions again.

**Uninstall:** quit Shapeshift from its menu and drag it from Applications to the Trash.

## For developers

Swift 6.2, SwiftUI and Apple frameworks only, with no third-party packages.

```sh
swift build              # debug build
scripts/test.sh          # run the tests
scripts/build-app.sh     # build/Shapeshift.app
```

`Sources/ShapeshiftCore` holds the conversion logic, and `Sources/Shapeshift` holds the app. To add a conversion, start in `FormatRegistry.swift`.

## License

[MIT](LICENSE)
