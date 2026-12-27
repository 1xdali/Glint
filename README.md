<div align="center">

<img src="Resources/AppIcon.png" width="108" height="108" alt="Glint app icon" />

<h1>Glint</h1>

<p><strong>A native screenshot tool for your Mac’s menu bar</strong><br />
Capture, annotate, and copy from a floating toolbar.</p>

<p><strong>English</strong> · <a href="README_CN.md">简体中文</a></p>

<p><code>macOS 14+</code> · <code>Apple Silicon &amp; Intel</code> · <code>Homebrew Cask</code></p>

<p><a href="https://github.com/1xdali/Glint/releases/download/v0.2.0/Glint-0.2.0.dmg"><strong>↓ Download for Mac (.dmg)</strong></a> · <a href="https://github.com/1xdali/Glint/releases">All releases</a></p>

<img src="assets/capture.png" width="820" alt="Glint’s floating annotation toolbar beneath a screenshot selection with an arrow, a rectangle, and a numbered marker" />

</div>

## Install

Open the [DMG](https://github.com/1xdali/Glint/releases/download/v0.2.0/Glint-0.2.0.dmg), drag **Glint** into Applications, and launch it from there. The current release is ad-hoc signed. If macOS blocks the first launch, see [Apple’s first-launch instructions](https://support.apple.com/en-us/102445).

### Homebrew

```sh
brew tap 1xdali/glint https://github.com/1xdali/Glint.git
brew trust 1xdali/glint
brew install --cask glint
```

Use `brew upgrade --cask glint` to update or `brew uninstall --cask glint` to remove it.

On your first capture, grant Glint screen recording access in **System Settings → Privacy & Security → Screen & System Audio Recording**. Reopen Glint if macOS asks you to.

## What you can do

- **Capture and annotate in place.** Grab a region, a window, or a display. The floating toolbar follows your selection. Draw arrows, add labels and numbered steps, or cover sensitive details before copying.
- **Capture a long page.** Scroll a selected area to stitch it into one image. Check the live preview before saving or copying.
- **Copy text from an image.** Select an area in OCR mode and copy the recognized Chinese or English text. Recognition runs on your Mac.
- **Record a region.** On macOS 15 or later, record part of a display and trim it before exporting as MP4 or GIF. MP4 supports system audio and microphone input. Camera overlay and pointer visibility are optional.

<div align="center">
<img src="assets/recording.png" width="490" alt="Dark recording toolbar with MP4 and GIF options, audio, camera, pointer, and start controls" />
<img src="assets/settings-en.png" width="296" alt="Glint settings with capture shortcuts, save location, and color choices" />
</div>

## Shortcuts

| Key | Action |
| --- | --- |
| `⌘⇧A` | Open the capture toolbar |
| `⌥⌘⇧A` | Copy the display under the pointer |
| `1`–`6` | Switch to Region, Window, Full Screen, Scroll, Record, or OCR before editing |
| `Space` | Switch between region and window capture |
| `Return` or `⌘C` | Copy the capture |
| `⌘S` | Save as PNG |
| `Esc` | Cancel |

Glint processes captures locally. Screenshots go to the clipboard by default. You can turn on **Auto-Save on Copy** in Settings and choose a folder and filename pattern.

## Build from source

Install Xcode or the Xcode Command Line Tools, then run the following commands from the cloned repository.

```sh
./scripts/build.sh
open ./Glint.app
```

See the [maintainer notes](docs/RELEASING.md) for tests, previews, and releases.
