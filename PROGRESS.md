# HARVIS Mobile — Progress

Recode of the Flutter app around a real OpenCode transport (HTTP + SSE + WebSocket PTY),
with a toggleable Offline/Sandbox simulator implementing the same transport contract.

## Done
- Slice 1 — Protocol layer (`lib/protocol/`):
  - Typed models for sessions, messages (text/reasoning/tool), permissions, forms, inbox, PTY, VCS, worktrees, MCP, models/agents/skills, context usage, stats, export.
  - `SseParser`, `decodeEventFrame`, `Backoff`, `SseReconnector` (exponential backoff + jitter, catch-up sync on reconnect).
  - Unified diff parser (`parseUnifiedDiff`, side-by-side rows).
  - `OpenCodeTransport` interface; `HttpOpenCodeTransport` (Basic auth with `opencode:<token>`, `/api/info`, `/api/pair`, `/auth/connect/:code`, `/api/session/*`, permissions, forms, fs, vcs, worktrees, PTY WebSocket, voice, models, MCP).
  - `SimulatorTransport` (offline sandbox with scripted streaming runs, permission gate, question forms, queue/steer, interrupt, revert, sandbox PTY).
  - `HarvCompanionClient` for HARVIS desktop companion endpoints.
  - 21 tests passing (`test/protocol_test.dart`).

## Next
- Slice 2 — App state/controller (profiles, pairing, sessions, live reducer, drafts, offline cache).
- Slice 3 — Responsive shell, themes, splash, pairing, home, sessions.
- Slice 4 — Streaming chat, cards, composer, command/file/mention sheets.
- Slice 5 — Files/diffs, xterm PTY, desktop control, settings, notifications.
- Slice 6 — Android APK, device verification, HARVIS companion + pytest, push.
