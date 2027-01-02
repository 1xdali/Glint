<div align="center">

<img src="Resources/AppIcon.png" width="108" height="108" alt="Glint 应用图标" />

<h1>Glint</h1>

<p><strong>原生 macOS 菜单栏截图工具</strong><br />
快捷键唤起，框选、标注和复制都在浮动工具栏里完成。</p>

<p><a href="README.md">English</a> · <strong>简体中文</strong></p>

<p><code>macOS 14+</code> · <code>Apple Silicon 与 Intel</code> · <code>Homebrew Cask</code></p>

<p><a href="https://github.com/1xdali/Glint/releases/download/v0.2.9/Glint-0.2.9.dmg"><strong>↓ 下载 Mac 版（.dmg）</strong></a> · <a href="https://github.com/1xdali/Glint/releases">所有版本</a></p>

<img src="assets/capture.png" width="820" alt="Glint 在截图选区下方显示浮动标注工具栏，选区内有箭头、矩形和序号" />

</div>

## 安装

1. 打开 [DMG 安装包](https://github.com/1xdali/Glint/releases/download/v0.2.9/Glint-0.2.9.dmg)，把 **Glint** 拖入「应用程序」，再从「应用程序」打开。
2. **如果 macOS 提示无法验证开发者**，确认安装包来自本仓库的 GitHub Releases，然后前往「系统设置 → 隐私与安全性」，向下滚动，找到 Glint 并点按「仍要打开」。按系统提示确认后，就能在菜单栏找到 Glint。 [Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)
3. **试一次截图。** 点击菜单栏的 Glint 图标，选择「截图」，按系统提示授予屏幕录制权限。若提示重新打开，请按系统提示重新启动 Glint。

### Homebrew

```sh
brew tap 1xdali/glint https://github.com/1xdali/Glint.git
brew trust 1xdali/glint
brew install --cask glint
```

升级用 `brew upgrade --cask glint`，卸载用 `brew uninstall --cask glint`。

Homebrew 下载的是同一个 DMG。安装完成后，如果 macOS 拦截首次打开，按上面的第 2 步操作。

## 你可以用 Glint 做什么

- **截完就地标注。** 框选区域，或截取窗口和整块屏幕。工具栏贴着选区，随手画箭头、写文字、标步骤，遮住敏感信息后就能复制。
- **把长页面截成一张图。** 框住需要的内容并向下滚动，Glint 会拼接画面。复制或保存前，可以先看拼接预览。
- **从图片里复制文字。** 用 OCR 模式框选文字，Glint 会在 Mac 上识别中英文，并给出可选取的文本。
- **只录屏幕的一部分。** macOS 15 或更新版本支持选区录屏。录完可裁剪首尾，导出 MP4 或 GIF。两种格式都可显示摄像头画中画和鼠标指针，MP4 还支持系统声音和麦克风。

<div align="center">
<img src="assets/recording.png" width="490" alt="深色录制工具栏，包含 MP4、GIF、声音、摄像头、指针和开始选项" />
<img src="assets/settings-zh.png" width="296" alt="Glint 设置，可调整快捷键、保存位置和主题色" />
</div>

## 常用快捷键

| 按键 | 操作 |
| --- | --- |
| `⌘⇧A` | 打开截图工具栏 |
| `⌥⌘⇧A` | 复制鼠标所在屏幕 |
| `1`–`6` | 标注前切换选区、窗口、全屏、滚动、录屏或 OCR |
| `空格` | 在选区和窗口模式之间切换 |
| `回车` 或 `⌘C` | 复制截图 |
| `⌘S` | 保存为 PNG |
| `Esc` | 取消 |

截图和识别都在本机完成。截图默认复制到剪贴板。想在复制时同时留一份文件，可以在设置里开启「复制后自动保存」，并选择保存路径和命名规则。

## 从源码构建

安装 Xcode 或 Xcode Command Line Tools 后，克隆本仓库并运行以下命令。

```sh
./scripts/build.sh
open ./Glint.app
```

测试、预览和发布流程见[维护文档](docs/RELEASING.md)。
