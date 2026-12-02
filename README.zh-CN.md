# MauTrail

轻量原生鼠标拖尾工具，支持 macOS 与 Windows。共享 Rust 动效引擎，不使用 WebView、不联网。

## 安装

从 [Releases](../../releases) 下载对应平台的预览版。
- macOS：打开 DMG，将 MauTrail.app 拖到同一窗口的 Applications（应用程序）快捷方式，然后推出磁盘映像，从应用程序启动。Apple Silicon 选择 arm64，Intel 选择 x86_64。
- Windows：解压 ZIP，运行 MauTrail.exe。当前是便携预览版。

默认跟随系统语言，菜单栏或托盘的“语言 / Language”子菜单支持切换简体中文和 English，修改即时生效。系统原生颜色选择器等对话框仍使用系统语言。升级前请先退出旧版本。

预览版本仍需实际设备测试，macOS 使用临时签名，Windows 未进行代码签名。
