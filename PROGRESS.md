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
- 8 controller tests + 21 protocol tests passing; `dart analyze lib test` clean.

## Next
- Slice 3: UI (shell, sessions drawer, timeline, composer, cards, screens).
- Slice 4: Settings, pairing/QR, error states, files, terminal, desktop control.
- Slice 5: HARVIS companion helper + pytest; APK build and device check.
