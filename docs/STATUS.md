# 0.1.0 Preview: development scope

## Preview 4
- macOS overlay uses public AppKit stationary collection behavior and screen-saver window level to address disappearing trails in Mission Control. Keeps mouse pass-through and on-demand rendering; no private APIs, new permissions or persistent polling. Window animations disabled. Real-device verification of Mission Control, Spaces transitions, full-screen applications and lock/sleep behavior is pending.

## Preview 3
- Build-only Pillow tooling derives transparent ICNS and ICO assets from the original approved icon; validates transparent corners. The app has no added runtime dependencies. Original artwork is retained as the source.

## Preview 2
- Simplified Chinese and English menus on both platforms, system language by default and a persistent manual override. Native system dialogs follow OS language.
- macOS DMG stages the app plus an Applications symlink and verifies both after mounting; ZIP stays app-only. Finder view is not customized.
- Existing effect settings and shared engine remain unchanged.

## Implemented in source
- Dependency-free shared Rust CPU renderer; eight independent effect presets (comet, neon, stardust, minimal ribbon, rainbow, ink, ghost outline, lightning).
- Native macOS AppKit accessory application with non-activating transparent screen-clipped panels; Windows Win32 tray application with click-through layered window.
- Always, speed, and accumulated-turn triggers; duration, width, opacity, glow, particle rate, color, enable/disable; local settings persistence and reset.
- Passive mouse observation, bounded history and particle counts, local bounding-region rasterization, animation timer stopped when inactive.
- Core unit tests for effects, bounds, invalid input, and fast trigger.
- No networking or browser runtime.

## Not complete / not verified
- This is a preview, not the complete design document implementation. Ghost uses a generic outline; ink and lightning are simplified approximations.
- Menu controls are stepped; no standalone live-preview editor, preset import/export, profile library, hotkey, click effects, login item, app exclusion or full-screen/battery policies yet.
- macOS renders in logical points; Windows uses physical pixels. True per-monitor DPI-equivalent sizing, cross-screen continuity, high-refresh-rate scheduling and richer geometry require refinement.
- Basic rendering happens on the event/UI thread. A separate rendering worker, adaptive quality and stronger allocation reuse require profiling.
- No real-device performance measurements or signed/notarized installer. Preview uses ad-hoc signed macOS app and unsigned Windows portable executable. Do not bypass security protections for untrusted files.
- No claim that the 5–15 MB resident-memory target has been met. Test permissions, visual quality, cursor responsiveness, screen boundaries, and CPU/memory on actual machines before general release.
