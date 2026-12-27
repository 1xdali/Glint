# Glint maintenance

## Verify a build

Use Swift 6 to run the tests and render sample interfaces with synthetic images and video.

```sh
swift test
./scripts/build.sh
./Glint.app/Contents/MacOS/Glint --render-preview .build/glint-preview
```

The tests cover annotation export, selection and display geometry, scroll stitching, Chinese and English OCR, media trimming and export, and preferences. Check system permission prompts, login item registration, physical displays, app-specific auto-scroll, and camera and audio inputs on a Mac.

## Publish a release

1. Bump the version and build number in `Resources/Info.plist` and push the change to `main`.
2. Run **macOS build and release** manually on `main`. The workflow tests the app, packages a universal DMG, and creates a GitHub Release draft with the disk image, SHA-256 checksum, and Homebrew cask.
3. Verify the draft assets and publish the release. Copy its `glint.rb` into `Casks/glint.rb` and update the direct download links in both READMEs. Release asset URLs and checksums stay fixed for a given version.

To package locally, run `./scripts/package-release.sh`. It writes the assets to `.build/releases/v<version>/`.

## Design references

- [Feishu screenshot workflow](https://www.feishu.cn/hc/zh-CN/articles/319286513754-使用截图功能)
- [CleanShot X menu](https://setapp.com/how-to/hide-icons-on-mac) and [settings](https://setapp.com/how-to/no-clutter-screen-capturing-for-mac)

Glint’s interface and app icon were created for this project.
