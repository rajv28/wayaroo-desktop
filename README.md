# Wayaroo Desktop (macOS & Windows)

Native desktop clients for **Wayaroo** by **Ozrsym Pty Ltd**, delivering hardware-accelerated 3D Earth, live transit, persistent orbital satellites, smooth continuous GPS tracking, Solar System exploration, and one-tap Back to Earth reset.

## Platforms

- **macOS 13+ (Apple Silicon & Intel Universal):** Native Swift + AppKit + `WKWebView` (Metal / WebGL2) + `CoreLocation` + `UserNotifications` + SHA-256 verified GitHub Releases auto-updater. Packaged as `.dmg` and `.pkg`.
- **Windows 10 & 11 (x64):** Native .NET 8 + Microsoft Edge `WebView2` (Direct3D11 / WebGL2) + geolocation auto-grant + Windows tray toast notifications + SHA-256 verified auto-updater. Packaged as per-user Inno Setup installer `.exe` and portable `.zip`.

## Keyboard Shortcuts

| Action | macOS | Windows |
|---|---|---|
| My Location (continuous GPS lock) | `⌘L` | `Ctrl+L` |
| Back to Earth (quick reset) | `⇧⌘E` | `Ctrl+Shift+E` |
| Solar System view | `⇧⌘U` | `Ctrl+Shift+U` |
| Toggle live satellites & orbits | `⇧⌘O` | `Ctrl+Shift+O` |
| Toggle 3D globe & terrain | `⇧⌘3` | `Ctrl+Shift+3` |
| Focus search | `⌘K` | `Ctrl+K` |
| Full screen | `⌃⌘F` | `F11` |

## Build Locally (macOS)

```bash
bash macos/build-macos.sh
```
