# HARVIS Mobile — Progress

## Slice 1 — Protocol & transports (done)
- Models, SSE parser/reconnector, unified diff parser, transport contract.
- `HttpOpenCodeTransport` (Basic auth, TLS pinning, SSE, WS PTY) and full `SimulatorTransport` sandbox.
- `HarvCompanionClient` for the HARVIS desktop companion.
- 21 protocol tests passing.

## Slice 2 — State layer (done)
- `lib/core/theme.dart`: 5 themes (HARVIS Dark, OpenCode Classic, OLED Black, High-Contrast Dark, Light).
- `lib/state/settings.dart`: persisted themes, text scale, delivery, quiet hours, TTS, haptics, drafts, pins, outbox.
- `lib/state/profiles.dart`: secure multi-desktop profile store (memory store for tests).
- `lib/state/controller.dart`: `HarvController` + `AppScope` — life cycle phases, pairing with TLS pin check, SSE catch-up, sessions, live streaming overlay, permissions/forms, revert, worktrees, MCP, notifications, offline cache/outbox.
- `lib/services/platform_services.dart`: notifications, TTS, haptics, share, permissions (noop for tests).
- 8 controller tests + 21 protocol tests passing.

## Slice 3 — UI (done)
- `lib/ui/pairing.dart`: splash, pairing (QR scanner, 6-digit code, direct URL/token, TLS pin trust dialog, multi-desktop list, Sandbox), error states (protocol mismatch, revoked, TLS mismatch, failure) with diagnostics.
- `lib/ui/chat.dart`: shell with drawer/sidebar + bottom nav, sessions list (search, pin, archive, rename, delete, fork, export), welcome home, timeline, composer (drafts, Steer/Queue, `/` commands, `@` file mentions, `/btw`, camera/gallery/file attachments, mic recording with waveform + playback + transcribe), model/agent/plan/worktree/permission sheets.
- `lib/ui/timeline.dart`: markdown + code blocks, thinking timer, tool cards (shell stop + fullscreen, file +/- diff jump, vision thumbnails, subagents), permission cards with countdown + details, question cards, long-press sheet (copy/TTS/fork/undo/share).
- `lib/ui/files.dart`: file browser, file viewer, session diffs and git diffs (unified + side-by-side).
- `lib/ui/terminal.dart`: xterm WebSocket PTY with tabs, search highlights, extra keys bar.
- `lib/ui/desktop.dart`: companion stats, screenshot pinch-zoom + tap-to-click, remote input, volume/brightness sliders, media controls, daemons/logs/stop.
- `lib/ui/settings.dart`: themes, text scale, delivery, haptics, notifications, quiet hours, TTS, desktops, cache clear, usage charts, catalog, diagnostics.
- `lib/services/audio.dart`: recorder + player.
- 5 widget tests; `flutter analyze` clean; 34 tests passing.

## Slice 4 — Desktop companion (done)
- `~/HARVIS/brain/mobile_companion.py`: authenticated companion on port 18792 (pairing codes, stats, daemons/logs/stop, screenshot, remote input, media/volume/brightness). State in `~/.harvis/companion.json`.
- `~/HARVIS/tests/test_mobile_companion.py`: 12 pytest tests passing.

## Slice 5 — APK build (done)
- `flutter build apk --debug` → `build/app/outputs/flutter-apk/app-debug.apk` (183 MB); copy at `dist/harvis-mobile-debug.apk` (gitignored).
- `android/build.gradle.kts`: force `compileSdk = 36` for subprojects (`file_picker` compiled against 34 while `flutter_plugin_android_lifecycle` requires 36).
- `flutter analyze` clean, 34 Flutter tests passing, 12 companion pytest tests passing.
- No Android device attached to `adb` after the machine restart, so install/launch/UI on the phone was not verified.

## Next
- Connect the phone (`adb devices`) and install `dist/harvis-mobile-debug.apk`.

## Slice 6 — Real-device bug fixes (done)
- `lib/ui/widgets.dart`: `Panel` paints its background through `Material` instead of a coloured `DecoratedBox`. Fixes the debug assertion "ListTile background color or ink splashes may be invisible" that fired when the tab `IndexedStack` built Settings.
- `lib/app.dart`: `RecoverableBuildError` no longer reads `Theme`/`MediaQuery`/`AppScope`. Fixes the framework assertion `_dependents.isEmpty` and the crash when the error widget was replaced.
- `lib/ui/widgets.dart` + sheets: `showAppSheet` reserves the keyboard inset once and caps height to the space left; removed duplicate `viewInsets` padding in terminal, chat and desktop sheets; new terminal, quick prompt and workspace sheets are scrollable. Fixes "BOTTOM OVERFLOWED BY 130 PIXELS" on the new terminal sheet.
- `lib/protocol/http_transport.dart`: PTY WebSocket sends `Origin` with scheme, host and port; refused upgrades fall back to a single-use ticket; PTY resize/delete carry the location directory; files, VCS and PTY requests retry against the desktop default location and strip trailing slashes. Fixes starting a terminal and listing files when a location or path is unusual.
- `lib/ui/files.dart`: lists retry once after 600 ms (desktop booting the location).
- 3 new widget tests (37 tests total), `flutter analyze` clean; live PTY WebSocket verified against the desktop server.

## Slice 7 — Desktop media notification (done)
- `lib/services/media_notification.dart`: ongoing silent notification (`harvis_desktop_media` channel) with the desktop player title/status/volume and Previous, Play/Pause and Next buttons. Button actions work in the foreground (controller callback) and in the background (top-level entry point reads the saved desktop profile and calls the companion).
- `lib/state/controller.dart`: polls companion media every 5 s while the setting is on and a companion is paired, updates only when the media changes, cancels when turned off or unpaired.
- `lib/state/settings.dart` + `lib/ui/settings.dart`: new "Desktop media controls" switch under Notifications & voice (off by default; asks for notification permission when turned on).
- `lib/services/platform_services.dart`: notification channel, action wiring, show/cancel media notification (no-op in tests).
- `flutter analyze` no errors/warnings, 45 Flutter tests pass. Not tested on the phone.
