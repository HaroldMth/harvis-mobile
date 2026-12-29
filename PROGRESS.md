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

## Slice 8 — HyperOS media notification + Hyper Island (done)
- Replaced the slice-7 flutter_local_notifications media notification with an `audio_service` + `just_audio` MediaSession that mirrors the desktop player. `lib/services/harvis_audio_handler.dart` publishes the desktop track, artist, duration, position and play state; buttons (previous, play/pause, next, seek) route back to the companion.
- `lib/services/media_notification.dart` (`DesktopMediaSession`) initializes `audio_service`, attaches the Hyper Island, publishes media, fetches album art via the companion, and clears on stop. Background entry point is now a no-op because `audio_service`'s foreground service handles background buttons itself.
- `lib/services/hyper_island.dart` + `android/.../HyperIsland.kt`: posts a second notification with Xiaomi `miui.focus.*` extras so the island appears on HyperOS 3. No-op on other phones. `status()` returns not_xiaomi / no_focus_permission.
- `MainActivity` now extends `AudioServiceActivity` and calls `HyperIsland.register(...)`.
- `AndroidManifest.xml`: WAKE_LOCK, FOREGROUND_SERVICE, FOREGROUND_SERVICE_MEDIA_PLAYBACK permissions; `AudioService` service, `MediaButtonReceiver`, `IslandActionReceiver`, and the Xiaomi `com.xiaomi.xms.APP_ID` + `BUILD_TYPE_DEBUG` meta-data.
- `DesktopMediaSession`/handler wiring is created at app start (`main.dart`) so the notification + island work with the app in the background. The `mediaNotification` settings toggle still drives polling (now 5 s, includes position/art).
- Companion (`~/HARVIS/brain/mobile_companion.py`) now reports `artist`, `duration`, `position` and `art` in `/companion/desktop/media`, adds a `/companion/desktop/art` endpoint (MPRIS cover), and accepts a `seek` action. Restarted on the desktop; 14 pytest tests pass.
- Verify: `flutter analyze` clean (only pre-existing curly-brace infos), 45 tests pass, `flutter build apk --debug` OK. Not tested on a real HyperOS 3 phone.

### Verified against Xiaomi's Development Guide (dev.mi.com detail?pId=2131 / pId=2161)
- `hasFocusPermission` uses `content://miui.statusbar.notification.public` + `canShowFocus(package)` — confirmed from the guide.
- The `miui.focus.param` JSON structure (protocol, business, enableFloat, updatable, ticker, aodTitle, param_island, baseInfo, hintInfo) follows the guide's template.
- Media Notifications auto-float on the island; the toggle is driven by the MediaSession PlaybackState (audio_service publishes it).

### Not verified / known gaps
- The Xiaomi `com.xiaomi.xms.APP_ID` is a placeholder (`YOUR_XIAOMI_APP_ID_PLACEHOLDER`). Must be replaced with a real APP_ID from Xiaomi's developer portal before release; HyperOS may ignore the island without it.
- Three-button expanded layout: previous/next are registered as `miui.focus.action_prev/_next` and the toggle uses `hintInfo`. A multi-action template from Xiaomi's template library that places all three buttons was not applied (documented TODO in `HyperIsland.kt`).
- The island's `miui.focus.paramtextInfo` text key follows the guide's example; not confirmed on a device.
- Two notifications (audio_service + island) both show on Xiaomi by design (known limit).
- The `mediaNotification` polling timer only runs while the app process is alive. Keeping it running with the app force-closed needs a dedicated foreground service beyond the media session.
- Not tested on a real HyperOS 3 phone (no Xiaomi device on adb). The phone used was a non-Xiaomi (not attached at build time).

## Slice 9 — Click-to-pair (Telegram button → app) + pairing fixes (done, 2026-12-26)
- Companion (`~/HARVIS/brain/mobile_companion.py`): one-time `/pair/<token>` link (TTL `LINK_TTL_SECONDS`, 15 min, single use). Tapping it mints a **fresh** OpenCode code (via local `POST /api/pair`) + companion code on the spot and serves a small HTML page with a `harvis://pair?url=&code=&companion=&ccode=` deep link (plus an Android `intent://` URL that targets `com.example.harvis_mobile` and falls back to the deep link). Invalid / reused / expired tokens get an error page.
- `~/HARVIS/tools/plugins/mobile_pairing.py`: `_pair_link()` stores the token, `_tg_send_button()` sends a Telegram message with an inline URL button "🔗 Click to pair" pointing at the LAN-reachable `/pair/<token>` URL. Emitted in the tool output as "Click-to-pair button sent to Telegram: <url>".
- Flutter pairing fixes (`lib/ui/pairing.dart`): removed `maxLength: 6` + `FilteringTextInputFormatter.digitsOnly` from the pairing-code field, so the 22-char OpenCode code can be typed by hand; label is now "Pairing code" with hint "6 digits or OpenCode code". `lib/protocol/http_transport.dart` keeps the server's own 401/404 wording instead of overwriting it with "Pairing code expired".
- Deep links: `android/.../DeepLink.kt` (MethodChannel `harvis/deeplink`, reads `Intent.data` at cold start + `onNewIntent`), `lib/services/deeplink.dart` (`DeepLinkService.pending` ValueNotifier<Map<String,String>?>`), manifest intent-filter for `harvis://pair` and `opencode://pair` (VIEW / DEFAULT / BROWSABLE). `main.dart` calls `DeepLinkService.init()`.
- Auto-pair: `_PairingScreenState._applyDeepLink()` fills URL / code / companion URL / companion code from the link and submits immediately (one tap). `app.dart` listens too and calls `controller.signOutToPairing()` when a link arrives while already paired.
- Build: `flutter build apk --release` OK (423 s) → 81.5 MB. ANDROID AGP only emitted v2 (v1 came out false), so the APK was re-signed with `apksigner --v1-signing-enabled true --v2-signing-enabled true --min-sdk-version 21 --ks ~/.android/debug.keystore` and verifies v1 **and** v2.
- Published: GitHub release `v1.0.2` on `HaroldMth/harvis` → asset `app-release.apk` (81,540,003 B). Local copy `dist/harvis-mobile-1.0.2.apk`.
- Verified: `/pair/<token>` returns HTTP 200 with the `harvis://pair?...` + `intent://...` links; manifest inside the APK has both `harvis`/`opencode` scheme+host `pair` entries; `aapt2 badging` = `com.example.harvis_mobile` versionCode 2 / 1.0.0, minSdk 24, targetSdk 36; Telegram inline button accepted by the Bot API.
- Network note: wlan0 is now `10.254.60.36` (was `192.168.18.127`); ufw rules added for `18801/tcp` and `18792/tcp` from `10.254.60.0/24`.
- Not tested on a real phone (no adb device attached at build time).
