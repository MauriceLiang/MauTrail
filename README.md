# MauTrail

Native, offline cursor effects for macOS and Windows, with a shared Rust engine.
This is an independently implemented **early preview**, not a finished 1.0 product.
See [development status](docs/STATUS.md) and [Actions](../../actions).

## Build
- Rust stable; no third-party Rust crates.
- macOS: Xcode Command Line Tools, AppKit, macOS 13+. Run `bash scripts/build-macos.sh`.
- Windows: Visual Studio Build Tools with Desktop C++, in an x64 Developer Command Prompt. Run `scripts\\build-windows.cmd`.

Choose a preset and adjust settings in the menu bar/tray. No network access, no WebView.
