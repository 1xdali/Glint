# Glint

原生 Swift / AppKit 菜单栏截图工具，支持 Apple Silicon 和 Intel Mac。截图和 OCR 需要 macOS 14 或更新版本，选区录屏需要 macOS 15 或更新版本。

## 安装

```sh
brew tap 1xdali/glint https://github.com/1xdali/Glint.git
brew trust 1xdali/glint
brew install --cask 1xdali/glint/glint
```

升级用 `brew upgrade --cask 1xdali/glint/glint`，卸载用 `brew uninstall --cask 1xdali/glint/glint`。也可以从 [GitHub Releases](https://github.com/1xdali/Glint/releases/latest) 下载 DMG，将 Glint 拖入「应用程序」。

首版采用临时签名，尚未经过 Apple 公证。首次启动若被 macOS 拦截，确认安装包来自本仓库后，可在「系统设置 → 隐私与安全性」中为 Glint 选择「仍要打开」。

## 从源码运行

构建使用 Apple Command Line Tools 或 Xcode，测试使用 Swift 6。

```sh
./scripts/build.sh
open ./Glint.app
```

首次打开会显示引导。首次截图请在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中允许 Glint。如果系统要求重启应用，退出后再打开。设置可调整两项快捷键、保存目录、文件名规则和登录自启动。登录启动默认关闭，由系统管理授权状态。

## 截图和标注

- **⌘⇧A** 打开截图入口。直接拖选区域，也可按 **1–6** 依次切换选区、窗口、全屏、滚动、录屏和 OCR。**空格**在选区与窗口之间切换。窗口与全屏模式单击确定目标后原地标注。**⌥⌘⇧A** 直接复制指针所在的显示器。
- 区域、窗口、全屏和滚动成图共用一条可拖动浮条。拖动八个蓝点调整裁切。选择矩形、椭圆、线、箭头、画笔、文字、序号、马赛克、遮挡或高亮。适用工具可设颜色和粗细。含敏感信息时可用不透明遮挡。
- **R/O/L/A/P/T/N/M/B/H** 选标注工具，**V** 回到选区移动，**I** 钉图，**X** 本地识别并复制中英文，**⌘Z** 撤销。双击、回车或 **⌘C** 复制，**⌘S** 保存 PNG，**Esc** 取消。独立 OCR 模式提供可选择文字的结果。
- 滚动框选正文，避开固定标题栏与滚动条。可手动缓慢向下滚，也可按「自动滚动」并按需授权辅助功能。侧边显示拼接预览，遇到接缝提示请回滚，重复纹理或动态页面可能无法稳定定位。可编辑、保存、取消或复制。
- 选择单屏内的区域后点录屏图标。MP4 支持系统声音和麦克风，MP4 与 GIF 均可选择摄像头画中画和鼠标指针。只在启用时申请摄像头或麦克风权限。录制条可拖动、暂停、继续或结束。之后可预览和拖动首尾手柄裁剪。MP4 复制为可粘贴文件，GIF 复制为图片数据。

主动保存才写入选择的目录，可用 `{date}` 和 `{time}` 命名。同名文件保留并加编号。录屏工作片段写入系统临时目录，关闭预览时清理，已复制到剪贴板的 MP4 文件保留在临时目录，供其他应用粘贴。截图和识别均在本机处理。

## 验证

```sh
swift test
./Glint.app/Contents/MacOS/Glint --render-preview .build/glint-preview-v2
```

渲染用合成图像及合成视频，并从实际 `NSMenu` 命令数据生成菜单预览。测试覆盖成图标注、媒体裁剪与 MP4/GIF 导出、选区和多屏坐标、滚动拼接、中英文 OCR、文件保持和偏好。真实授权、登录项注册、系统菜单追踪、物理多屏目视闪烁、第三方内容自动滚动和设备音视频须实机验收。

## 发布

提交 `Resources/Info.plist` 中的新版本号后，在 main 上手动运行 **macOS build and release**。它会先运行测试，再生成通用 DMG、SHA-256 校验文件和 Cask，并创建 GitHub Release 草稿。确认草稿后发布 Release，再把该 Release 附带的 `glint.rb` 同步到 `Casks/glint.rb`，让 Homebrew 用户收到升级。保持同一版本的 DMG 和校验值一致，每次更新用新版本号。

本地运行 `./scripts/package-release.sh` 可生成同样的产物，输出目录为 `.build/releases/v<版本>/`。

参考 [飞书截图](https://www.feishu.cn/hc/zh-CN/articles/319286513754-使用截图功能)、[CleanShot X 菜单](https://setapp.com/how-to/hide-icons-on-mac)、[CleanShot X 设置](https://setapp.com/how-to/no-clutter-screen-capturing-for-mac) 和用户提供的流程图。Glint 界面与图标为独立实现。
