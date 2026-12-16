import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import '../protocol/models.dart';
import '../services/audio.dart';
import '../state/controller.dart';
import 'desktop.dart';
import 'files.dart';
import 'settings.dart';
import 'terminal.dart';
import 'timeline.dart';
import 'widgets.dart';

class _ShellScope extends InheritedWidget {
  final VoidCallback openSessions;
  final VoidCallback openSessionOptions;
  const _ShellScope({required this.openSessions, required this.openSessionOptions, required super.child});
  static _ShellScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_ShellScope>();
  @override
  bool updateShouldNotify(_ShellScope oldWidget) => false;
}

/// Main shell: sessions drawer/sidebar, chat timeline, composer, and bottom
/// navigation for Files, Terminal, Desktop and Settings.
class ChatShell extends StatefulWidget {
  const ChatShell({super.key});
  @override
  State<ChatShell> createState() => _ChatShellState();
}

class _ChatShellState extends State<ChatShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final wide = MediaQuery.of(context).size.width >= 900;
    final pages = <Widget>[
      const ChatPane(),
      const FilesPage(),
      const TerminalPage(),
      const DesktopPage(),
      const SettingsPage(),
    ];
    final body = _tab == 0 ? pages[0] : IndexedStack(index: _tab, children: pages);
    return _ShellScope(
      openSessions: () => _scaffoldKey.currentState?.openDrawer(),
      openSessionOptions: () => showSessionOptions(context),
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: colors.background,
        drawer: wide ? null : const Drawer(width: 310, child: SafeArea(child: SessionsSidebar())),
        body: SafeArea(
          bottom: false,
          child: Row(
            children: [
              if (wide && _tab == 0)
                Container(width: 310, decoration: BoxDecoration(color: colors.surface, border: Border(right: BorderSide(color: colors.border))), child: const SessionsSidebar()),
              Expanded(child: body),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          height: 62,
          backgroundColor: colors.surface,
          indicatorColor: colors.primarySoft,
          selectedIndex: _tab,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(icon: const Icon(Icons.forum_outlined), selectedIcon: const Icon(Icons.forum_rounded), label: 'Chat'),
            NavigationDestination(icon: _badge(c.unreadNotifications, const Icon(Icons.folder_outlined)), selectedIcon: const Icon(Icons.folder_rounded), label: 'Files'),
            NavigationDestination(icon: const Icon(Icons.terminal_outlined), selectedIcon: const Icon(Icons.terminal_rounded), label: 'Terminal'),
            NavigationDestination(icon: const Icon(Icons.desktop_windows_outlined), selectedIcon: const Icon(Icons.desktop_windows_rounded), label: 'Desktop'),
            NavigationDestination(icon: _badge(c.unreadNotifications, const Icon(Icons.tune_outlined)), selectedIcon: const Icon(Icons.tune_rounded), label: 'Settings'),
          ],
        ),
      ),
    );
  }

  Widget _badge(int n, Widget icon) {
    if (n <= 0) return icon;
    return Badge(label: Text(n > 9 ? '9+' : '$n'), child: icon);
  }
}

/// Sessions list: search, new session, active/archived sessions with
/// rename/pin/archive/delete actions, workspace switcher.
class SessionsSidebar extends StatelessWidget {
  const SessionsSidebar({super.key});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final list = c.visibleSessions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
          child: Row(
            children: [
              const HarvMark(size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('HARVIS', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: colors.text)),
                    Text(c.isSandbox ? 'Sandbox simulator' : (c.serverInfo?.hostname ?? c.profile?.name ?? 'OpenCode'), maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 10.5, color: c.isSandbox ? colors.secondary : colors.textMuted)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Desktop control',
                icon: Icon(Icons.desktop_windows_outlined, size: 20, color: colors.textMuted),
                onPressed: () => showDesktopControlSheet(context),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: c.phase == ConnectionPhase.ready ? () => showNewSessionSheet(context) : null,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(38), padding: const EdgeInsets.symmetric(horizontal: 10)),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New session', style: TextStyle(fontSize: 13)),
                ),
              ),
              IconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, size: 20, color: colors.textMuted), onPressed: c.sessionsLoading ? null : c.refreshSessions),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: TextField(
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search sessions…',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              suffixIcon: c.sessionSearch.isNotEmpty
                  ? IconButton(icon: const Icon(Icons.close_rounded, size: 16), onPressed: () => c.refreshSessions(search: ''))
                  : null,
            ),
            onChanged: (v) => c.refreshSessions(search: v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 8, 4),
          child: Row(
            children: [
              Icon(Icons.folder_open_rounded, size: 13, color: colors.textFaint),
              const SizedBox(width: 5),
              Expanded(child: Text(c.workspace, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: colors.textMuted))),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => showChangeWorkspaceSheet(context),
                child: Padding(padding: const EdgeInsets.all(3), child: Icon(Icons.swap_horiz_rounded, size: 16, color: colors.primary)),
              ),
            ],
          ),
        ),
        if (c.profiles.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final p in c.profiles)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Pill(
                        label: '${p.name}${p.id == c.profile?.id ? ' · active' : ''}',
                        color: p.id == c.profile?.id ? colors.primary : colors.textMuted,
                        icon: p.isSandbox ? Icons.science_outlined : Icons.computer_rounded,
                        onTap: p.id == c.profile?.id ? null : () => c.switchProfile(p.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: c.sessionsLoading && list.isEmpty
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : list.isEmpty
                  ? EmptyState(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: c.sessions.isEmpty ? 'No sessions yet' : 'No matches',
                      subtitle: c.sessions.isEmpty ? 'Start a new session to talk to the OpenCode agent on your desktop.' : 'Try a different search.',
                      action: c.phase == ConnectionPhase.ready ? FilledButton.icon(onPressed: () => showNewSessionSheet(context), icon: const Icon(Icons.add_rounded), label: const Text('New session')) : null,
                    )
                  : RefreshIndicator(
                      onRefresh: () => c.refreshSessions(),
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                        itemCount: list.length,
                        itemBuilder: (ctx, i) => _SessionRow(session: list[i]),
                      ),
                    ),
        ),
        if (c.archivedSessions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Panel(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              onTap: () => showArchivedSheet(context),
              child: Row(
                children: [
                  Icon(Icons.archive_outlined, size: 16, color: colors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Archived (${c.archivedSessions.length})', style: TextStyle(fontSize: 13, color: colors.textMuted, fontWeight: FontWeight.w600))),
                  Icon(Icons.chevron_right_rounded, size: 18, color: colors.textMuted),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SessionRow extends StatelessWidget {
  final SessionInfo session;
  const _SessionRow({required this.session});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final active = c.activeSessionId == session.id;
    final pinned = c.settings.isPinned(session.id);
    final running = c.isRunning(session.id);
    final perms = c.pendingPermissionCountFor(session.id);
    final forms = c.pendingFormCountFor(session.id);
    final title = session.displayTitle;
    final preview = title.length > 34 ? '${title.substring(0, 34)}…' : title;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: active ? colors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            c.openSession(session.id);
            final scope = _ShellScope.maybeOf(context);
            if (scope != null && Scaffold.of(context).hasDrawer) Navigator.of(context).pop();
          },
          onLongPress: () => showSessionActionSheet(context, session),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(color: active ? colors.primary.withValues(alpha: 0.22) : colors.surfaceRaised, borderRadius: BorderRadius.circular(8)),
                  child: running
                      ? Padding(padding: const EdgeInsets.all(7), child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary))
                      : Icon((session.agent ?? 'build') == 'plan' ? Icons.checklist_rounded : Icons.bolt_rounded, size: 15, color: active ? colors.primary : colors.textMuted),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: active ? FontWeight.w700 : FontWeight.w600, color: colors.text)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (pinned) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.push_pin_rounded, size: 11, color: colors.warning)),
                          Flexible(child: Text(formatRelative(session.time.updated > 0 ? session.time.updated : session.time.created), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: colors.textFaint))),
                          if (perms > 0) Padding(padding: const EdgeInsets.only(left: 6), child: Pill(label: '$perms approval${perms == 1 ? '' : 's'}', color: colors.warning)),
                          if (forms > 0) Padding(padding: const EdgeInsets.only(left: 4), child: Pill(label: 'question', color: colors.secondary)),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  tooltip: 'Session actions',
                  icon: Icon(Icons.more_vert_rounded, color: colors.textMuted),
                  onPressed: () => showSessionActionSheet(context, session),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The chat view: header, offline banner, timeline, pending cards, composer.
class ChatPane extends StatefulWidget {
  const ChatPane({super.key});
  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> {
  final ScrollController _scroll = ScrollController();
  String? _lastSession;
  int _lastCount = 0;
  bool _userScrolledUp = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _maybeScroll(bool force) {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    final nearBottom = max - _scroll.position.pixels < 140;
    if (force || nearBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
      });
    }
  }

  Future<void> _jumpToDiff(String file) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => FilesPage(initialFile: file, initialTab: 1)));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final sid = c.activeSessionId;
    final session = c.activeSession;
    final messages = sid == null ? const <SessionMessage>[] : c.messagesFor(sid);
    if (sid != _lastSession) {
      _lastSession = sid;
      _lastCount = messages.length;
      _userScrolledUp = false;
      if (sid != null) _maybeScroll(true);
    } else if (messages.length != _lastCount) {
      _lastCount = messages.length;
      _maybeScroll(false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (sid != null && !_userScrolledUp) _maybeScroll(false);
    });

    final pendingPerms = c.permissions.where((p) => sid == null || p.sessionID == sid || p.sessionID.isEmpty).toList();
    final pendingForms = c.forms.where((f) => sid == null || f.sessionID == sid || f.sessionID.isEmpty).toList();

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: _ShellScope.maybeOf(context) != null && MediaQuery.of(context).size.width < 900
            ? Builder(builder: (ctx) => IconButton(icon: const Icon(Icons.menu_rounded), onPressed: () => Scaffold.of(ctx).openDrawer()))
            : null,
        automaticallyImplyLeading: false,
        titleSpacing: _ShellScope.maybeOf(context) != null && MediaQuery.of(context).size.width < 900 ? 0 : 14,
        title: sid == null
            ? Row(children: [const HarvMark(size: 24), const SizedBox(width: 8), Text('HARVIS', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: colors.text))])
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showSessionOptions(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(session?.displayTitle ?? 'Session', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: colors.text))),
                        const SizedBox(width: 4),
                        Icon(Icons.expand_more_rounded, size: 17, color: colors.textMuted),
                      ],
                    ),
                    Row(
                      children: [
                        if (c.isSandbox) const Padding(padding: EdgeInsets.only(right: 5), child: Pill(label: 'Sandbox', color: Color(0xFFBC8CFF))),
                        if (c.eventConnected) _dot(colors.success) else _dot(colors.warning),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            c.isOffline ? 'Offline · read-only' : (c.eventConnected ? 'live' : 'reconnecting${c.reconnectAttempt > 0 ? ' (try ${c.reconnectAttempt})' : ''}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(context, size: 10.5, color: c.isOffline ? colors.warning : colors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        actions: [
          if (c.settings.autoPlayTts)
            IconButton(tooltip: 'Stop speaking', icon: const Icon(Icons.volume_off_rounded, size: 20), onPressed: () => c.services.stopSpeaking())
          else
            IconButton(tooltip: 'Session actions', icon: const Icon(Icons.more_horiz_rounded, size: 22), onPressed: () => showSessionOptions(context)),
        ],
      ),
      body: Column(
        children: [
          if (c.phase == ConnectionPhase.offline) _OfflineBanner(controller: c),
          if (c.lastError != null && c.phase == ConnectionPhase.ready)
            Container(
              width: double.infinity,
              color: colors.dangerSoft,
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 16, color: colors.danger),
                  const SizedBox(width: 8),
                  Expanded(child: Text(c.lastError!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.text))),
                  IconButton(visualDensity: VisualDensity.compact, iconSize: 16, onPressed: c.consumeError, icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
          Expanded(
            child: sid == null
                ? const _WelcomePane()
                : RefreshIndicator(
                    onRefresh: c.refreshActiveSession,
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n is UserScrollNotification) {
                          _userScrolledUp = n.direction == ScrollDirection.idle ? _userScrolledUp : (n.metrics.maxScrollExtent - n.metrics.pixels > 140);
                        }
                        return false;
                      },
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                        itemCount: messages.length + (c.messagesLoading(sid) && messages.isEmpty ? 1 : 0) + (messages.isEmpty && !c.messagesLoading(sid) ? 1 : 0),
                        itemBuilder: (ctx, i) {
                          if (messages.isEmpty) {
                            if (c.messagesLoading(sid)) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
                            return EmptyState(
                              icon: Icons.waving_hand_outlined,
                              title: 'Start the conversation',
                              subtitle: 'Send a prompt below. The agent runs on ${c.serverInfo?.hostname ?? 'your desktop'} in ${c.workspace}.',
                            );
                          }
                          final m = messages[i];
                          final isLast = i == messages.length - 1;
                          return MessageTile(
                            key: ValueKey('${sid}_${m.id}_${m.completed ?? 0}_${m.content.length}'),
                            message: m,
                            isLast: isLast && c.isRunning(sid),
                            running: c.isRunning(sid),
                            turnStartedAt: c.turnStartedAt[sid],
                            onJumpDiff: _jumpToDiff,
                          );
                        },
                      ),
                    ),
                  ),
          ),
          if (pendingPerms.isNotEmpty || pendingForms.isNotEmpty || c.inbox.isNotEmpty || (sid != null && c.resolvedPermissions.isNotEmpty))
            _PendingStrip(sessionId: sid),
          if (sid != null) _Composer(key: ValueKey('composer_$sid'), sessionId: sid) else const _NewSessionComposer(),
        ],
      ),
    );
  }

  Widget _dot(Color col) => Container(width: 7, height: 7, decoration: BoxDecoration(color: col, shape: BoxShape.circle));
}

class _OfflineBanner extends StatelessWidget {
  final HarvController controller;
  const _OfflineBanner({required this.controller});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pendingCount = controller.settings.offlinePendingCount;
    return Container(
      width: double.infinity,
      color: colors.warningSoft,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off_rounded, size: 17, color: colors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Offline · read-only', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.text)),
                Text(
                  'Showing cached sessions. New prompts are saved to the draft queue${pendingCount > 0 ? ' ($pendingCount waiting)' : ''} and sent when the desktop returns.',
                  style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.35),
                ),
              ],
            ),
          ),
          TextButton(onPressed: () => controller.retryConnection(), child: const Text('Reconnect')),
        ],
      ),
    );
  }
}

class _WelcomePane extends StatelessWidget {
  const _WelcomePane();
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
      children: [
        const AsciiHarvisHero(compact: true),
        const SizedBox(height: 8),
        Text('HARVIS on your desktop, in your pocket.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.text)),
        const SizedBox(height: 4),
        Text('OpenCode server · ${c.serverInfo?.version ?? 'unknown'} · ${c.serverInfo?.hostname ?? ''}', textAlign: TextAlign.center, style: monoStyle(context, size: 11, color: colors.textMuted)),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: c.phase == ConnectionPhase.ready ? () => showNewSessionSheet(context) : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('New session'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: c.phase == ConnectionPhase.ready ? () => showQuickPromptSheet(context) : null,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                icon: const Icon(Icons.bolt_rounded, size: 18),
                label: const Text('Quick prompt'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const SectionTitle('Continue where you left off'),
        if (c.visibleSessions.isEmpty)
          Panel(child: Text('No sessions in ${c.workspace}. Create one to get started.', style: TextStyle(fontSize: 13, color: colors.textMuted)))
        else
          for (final s in c.visibleSessions.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                onTap: () => c.openSession(s.id),
                child: Row(
                  children: [
                    Icon((s.agent ?? 'build') == 'plan' ? Icons.checklist_rounded : Icons.bolt_rounded, size: 18, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text)),
                          Text('${s.agent ?? 'build'} · ${s.model?.id ?? 'default'} · ${formatRelative(s.time.updated > 0 ? s.time.updated : s.time.created)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: colors.textMuted)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: colors.textMuted),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 10),
        const SectionTitle('Workspace'),
        Panel(
          child: Row(
            children: [
              Icon(Icons.folder_open_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(c.workspace, style: monoStyle(context, size: 12))),
              TextButton(onPressed: () => showChangeWorkspaceSheet(context), child: const Text('Change')),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Pill(label: '${c.mcpConnectedCount}/${c.mcpServers.length} MCP connected', icon: Icons.hub_outlined, color: colors.success),
            Pill(label: '${c.models.length} models', icon: Icons.memory_rounded, color: colors.primary),
            Pill(label: '${c.agents.length} agents', icon: Icons.smart_toy_outlined, color: colors.secondary),
            if (c.isSandbox) const Pill(label: 'Sandbox (local simulator)', icon: Icons.science_outlined, color: Color(0xFFBC8CFF)),
          ],
        ),
      ],
    );
  }
}

class _PendingStrip extends StatelessWidget {
  final String? sessionId;
  const _PendingStrip({this.sessionId});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final perms = c.permissions.where((p) => sessionId == null || p.sessionID == sessionId || p.sessionID.isEmpty).toList();
    final forms = c.forms.where((f) => sessionId == null || f.sessionID == sessionId || f.sessionID.isEmpty).toList();
    final resolved = sessionId == null ? const <String>[] : c.resolvedPermissions.entries.where((e) => !c.permissions.any((p) => p.id == e.key)).map((e) => e.value).toList();
    final showInbox = c.inbox.isNotEmpty;
    if (perms.isEmpty && forms.isEmpty && !showInbox && resolved.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.48),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(color: colors.background, border: Border(top: BorderSide(color: colors.border))),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showInbox)
                Panel(
                  padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                  color: colors.surfaceRaised,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.queue_rounded, size: 15, color: colors.primary),
                          const SizedBox(width: 6),
                          Text('Queued (${c.inbox.length})', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: colors.text)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      for (final item in c.inbox)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Pill(label: item.delivery, color: item.delivery == 'steer' ? colors.warning : colors.primary),
                              const SizedBox(width: 6),
                              Expanded(child: Text(item.type == 'user' ? item.text : '[${item.type}] ${item.text}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.text))),
                              IconButton(visualDensity: VisualDensity.compact, iconSize: 16, tooltip: 'Cancel queued item', onPressed: () => c.cancelInbox(item.id), icon: const Icon(Icons.close_rounded)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              for (final f in forms) Padding(padding: const EdgeInsets.only(bottom: 2), child: FormCard(form: f)),
              for (final p in perms) Padding(padding: const EdgeInsets.only(bottom: 2), child: PermissionCard(key: ValueKey(p.id), request: p)),
              for (final r in resolved.take(2))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 14, color: colors.success),
                      const SizedBox(width: 6),
                      Expanded(child: Text(r, style: TextStyle(fontSize: 12, color: colors.textMuted))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewSessionComposer extends StatelessWidget {
  const _NewSessionComposer();
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    return Container(
      decoration: BoxDecoration(color: colors.surface, border: Border(top: BorderSide(color: colors.border))),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Row(
        children: [
          Expanded(child: Text('Pick a session, or start a new one.', style: TextStyle(fontSize: 13, color: colors.textMuted))),
          FilledButton.icon(
            onPressed: c.phase == ConnectionPhase.ready ? () => showNewSessionSheet(context) : null,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('New session'),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  final String sessionId;
  const _Composer({super.key, required this.sessionId});
  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  final RecorderService _recorder = RecorderService();
  final VoicePlayerService _player = VoicePlayerService();
  List<PromptFile> _attachments = [];
  String _delivery = 'steer';
  bool _recording = false;
  int _recSeconds = 0;
  final List<double> _levels = [];
  Timer? _recTimer;
  Timer? _mentionDebounce;
  StreamSubscription<double>? _levelSub;
  List<FsEntry> _mentions = [];
  bool _searchingMentions = false;
  bool _sending = false;
  String? _playingPath;

  HarvController? _controller;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = AppScope.read(context);
    if (!_loaded) {
      _loaded = true;
      _text.text = _controller!.settings.draftFor(widget.sessionId);
      _delivery = _controller!.settings.defaultDelivery;
      _text.addListener(_onTextChanged);
      _player.playingStream.listen((_) {
        if (mounted) setState(() => _playingPath = _player.playingPath);
      });
    }
  }

  @override
  void dispose() {
    _text.removeListener(_onTextChanged);
    _controller?.settings.setDraft(widget.sessionId, _text.text);
    _text.dispose();
    _focus.dispose();
    _recTimer?.cancel();
    _levelSub?.cancel();
    _mentionDebounce?.cancel();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final c = AppScope.read(context);
    c.settings.setDraft(widget.sessionId, _text.text);
    final m = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(_text.text);
    if (m == null) {
      if (_mentions.isNotEmpty || _searchingMentions) setState(() { _mentions = []; _searchingMentions = false; });
      return;
    }
    final q = m.group(1) ?? '';
    _mentionDebounce?.cancel();
    _mentionDebounce = Timer(const Duration(milliseconds: 140), () => _searchMentions(q));
  }

  Future<void> _searchMentions(String q) async {
    final t = AppScope.read(context).transport;
    if (t == null) return;
    setState(() => _searchingMentions = true);
    try {
      final res = await t.findFs(q, directory: AppScope.read(context).workspace, limit: 12);
      if (!mounted) return;
      setState(() {
        _mentions = res;
        _searchingMentions = false;
      });
    } catch (_) {
      if (mounted) setState(() { _mentions = []; _searchingMentions = false; });
    }
  }

  void _applyMention(FsEntry e) {
    final text = _text.text.replaceFirstMapped(RegExp(r'(?:^|\s)@([^\s@]*)$'), (m) {
      final prefix = m[0]!.startsWith(' ') ? ' ' : '';
      return '$prefix@${e.path} ';
    });
    _text.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    setState(() => _mentions = []);
  }

  Future<void> _send() async {
    if (_sending) return;
    final c = AppScope.read(context);
    final raw = _text.text.trim();
    if (raw.isEmpty && _attachments.isEmpty) return;
    if (raw == '/btw' || raw == '/') return;
    setState(() => _sending = true);
    // Slash command: single token from the server command list.
    final cmdMatch = RegExp(r'^/([a-zA-Z0-9_\-\.]+)(?:\s+([\s\S]*))?$').firstMatch(raw);
    if (cmdMatch != null && c.commands.any((cmd) => cmd.name == cmdMatch.group(1))) {
      final name = cmdMatch.group(1)!;
      final args = cmdMatch.group(2) ?? '';
      _text.clear();
      await c.sendCommand(name, args);
    } else {
      var body = raw;
      var delivery = _delivery;
      if (body.startsWith('/btw ')) {
        body = body.substring(5).trim();
        delivery = 'steer';
      }
      final files = List<PromptFile>.from(_attachments);
      _text.clear();
      setState(() {
        _attachments = [];
        _mentions = [];
      });
      await c.sendPrompt(body, files: files, sessionId: widget.sessionId, deliveryOverride: delivery);
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _pickImage(ImageSource source) async {
    final c = AppScope.read(context);
    if (source == ImageSource.camera) {
      final ok = await c.services.requestCamera();
      if (!ok) return;
    }
    try {
      final picker = ImagePicker();
      final XFile? file = source == ImageSource.camera ? await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 82) : await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 82);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 4 * 1024 * 1024) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Image is larger than 4 MB'), behavior: SnackBarBehavior.floating));
        return;
      }
      final mime = _guessMime(file.name);
      setState(() => _attachments.add(PromptFile(uri: 'data:$mime;base64,${base64Encode(bytes)}', name: file.name, mime: mime)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not pick image: $e'), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(allowMultiple: true, withData: false);
      if (res == null) return;
      final files = <PromptFile>[];
      for (final f in res.files) {
        if (f.path != null) files.add(PromptFile(uri: Uri.file(f.path!).toString(), name: f.name, mime: _guessMime(f.name)));
      }
      if (mounted) setState(() => _attachments.addAll(files));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not pick file: $e'), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      _recTimer?.cancel();
      _levelSub?.cancel();
      final path = await _recorder.stop();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _levels.clear();
      });
      if (path != null && File(path).existsSync()) {
        setState(() => _attachments.add(PromptFile(uri: Uri.file(path).toString(), name: 'voice_note_${DateTime.now().millisecondsSinceEpoch}.m4a', mime: 'audio/mp4')));
      }
      return;
    }
    final ok = await AppScope.read(context).services.requestMic();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Microphone permission is required'), behavior: SnackBarBehavior.floating));
      return;
    }
    final started = await _recorder.start();
    if (!mounted) return;
    if (!started) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not start recording'), behavior: SnackBarBehavior.floating));
      return;
    }
    setState(() {
      _recording = true;
      _recSeconds = 0;
      _levels
        ..clear()
        ..addAll(List.filled(24, 0.08));
    });
    _levelSub = _recorder.levels.listen((v) {
      if (!mounted) return;
      setState(() {
        _levels.add(v);
        if (_levels.length > 42) _levels.removeAt(0);
      });
    });
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _recSeconds++);
    });
  }

  Future<void> _cancelRecord() async {
    _recTimer?.cancel();
    _levelSub?.cancel();
    await _recorder.cancel();
    if (mounted) {
      setState(() {
        _recording = false;
        _levels.clear();
      });
    }
  }

  void _attachMenu() async {
    final colors = context.colors;
    await showAppSheet<void>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader('Attach', subtitle: 'Images are sent inline. Files are referenced by path.'),
          ListTile(leading: Icon(Icons.photo_camera_outlined, color: colors.primary), title: const Text('Take photo'), onTap: () { Navigator.pop(ctx); _pickImage(ImageSource.camera); }),
          ListTile(leading: Icon(Icons.photo_library_outlined, color: colors.primary), title: const Text('Choose from gallery'), onTap: () { Navigator.pop(ctx); _pickImage(ImageSource.gallery); }),
          ListTile(leading: Icon(Icons.attach_file_rounded, color: colors.primary), title: const Text('Pick files'), onTap: () { Navigator.pop(ctx); _pickFile(); }),
          ListTile(leading: Icon(Icons.terminal_rounded, color: colors.primary), title: const Text('Insert @file mention'), onTap: () { Navigator.pop(ctx); _text.text = '${_text.text}@'; _text.selection = TextSelection.collapsed(offset: _text.text.length); _focus.requestFocus(); }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _showSlashSheet() async {
    final c = AppScope.read(context);
    final colors = context.colors;
    await showAppSheet<void>(
      context,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader('/ Commands', subtitle: 'Server commands and mobile helpers'),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                _cmdTile(ctx, colors, '/btw', 'Add a side note while the agent is running (steers the turn)', () => _text.text = '/btw '),
                if (c.commands.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('No server commands available.', style: TextStyle(color: colors.textMuted, fontSize: 13))),
                for (final cmd in c.commands) _cmdTile(ctx, colors, '/${cmd.name}', cmd.description, () => _text.text = '/${cmd.name} '),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cmdTile(BuildContext ctx, HarvisColors colors, String name, String desc, VoidCallback onPick) {
    return ListTile(
      dense: true,
      leading: Icon(Icons.chevron_right_rounded, color: colors.primary),
      title: Text(name, style: monoStyle(ctx, size: 13, color: colors.text, weight: FontWeight.w700)),
      subtitle: desc.isEmpty ? null : Text(desc, style: TextStyle(fontSize: 12, color: colors.textMuted)),
      onTap: () {
        Navigator.pop(ctx);
        onPick();
        final text = _text.text;
        _text.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
        _focus.requestFocus();
        _onTextChanged();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final offline = c.phase != ConnectionPhase.ready;
    final running = c.isRunning(widget.sessionId);
    final status = c.sendStatus[widget.sessionId];
    final session = c.activeSession;
    final usage = c.contextUsage;
    final pendingCount = c.settings.offlineOutbox[widget.sessionId]?.length ?? 0;
    final canSend = !_sending && (_text.text.trim().isNotEmpty || _attachments.isNotEmpty);
    return Container(
      decoration: BoxDecoration(color: colors.surface, border: Border(top: BorderSide(color: colors.border))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (usage != null && usage.hasData)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ContextMeterBar(fraction: usage.fraction, used: usage.used, limit: usage.limit, label: 'Context · ${session?.model?.id ?? ''}'),
                ),
              if (_mentions.isNotEmpty || _searchingMentions)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  constraints: const BoxConstraints(maxHeight: 170),
                  decoration: BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(10), border: Border.all(color: colors.border)),
                  child: _searchingMentions && _mentions.isEmpty
                      ? const Padding(padding: EdgeInsets.all(10), child: LinearProgressIndicator(minHeight: 2))
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: _mentions.length,
                          itemBuilder: (ctx, i) {
                            final e = _mentions[i];
                            return InkWell(
                              onTap: () => _applyMention(e),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Row(
                                  children: [
                                    Icon(e.isDir ? Icons.folder_outlined : Icons.description_outlined, size: 15, color: colors.primary),
                                    const SizedBox(width: 7),
                                    Expanded(child: Text(e.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12))),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              if (_attachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _attachments.length; i++) _attachmentChip(context, _attachments[i], i),
                      ],
                    ),
                  ),
                ),
              if (_recording)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(Icons.fiber_manual_record, color: colors.danger, size: 14),
                      const SizedBox(width: 6),
                      Text('Recording ${_recSeconds ~/ 60}:${(_recSeconds % 60).toString().padLeft(2, '0')} · ${_recorder.elapsed.inSeconds}s', style: monoStyle(context, size: 11.5, color: colors.textMuted)),
                      const Spacer(),
                      TextButton(onPressed: _cancelRecord, child: const Text('Cancel', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              if (_recording)
                SizedBox(
                  height: 30,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final v in _levels)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: Container(height: 4 + v * 24, decoration: BoxDecoration(color: colors.primary.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(2))),
                          ),
                        ),
                    ],
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Attach',
                    onPressed: _recording ? null : _attachMenu,
                    icon: Icon(Icons.add_circle_outline_rounded, size: 25, color: colors.primary),
                  ),
                  IconButton(
                    tooltip: _recording ? 'Stop and attach voice note' : 'Record voice note',
                    onPressed: _toggleRecord,
                    icon: Icon(_recording ? Icons.stop_circle_rounded : Icons.mic_none_rounded, size: 24, color: _recording ? colors.danger : colors.textMuted),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      enabled: !_recording,
                      minLines: 1,
                      maxLines: 6,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: offline ? 'Offline: prompt will be queued…' : (running ? 'Steer or queue a follow-up…' : 'Ask HARVIS… (/ commands, @ files)'),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      onSubmitted: (_) {
                        if (_delivery == 'steer' || !running) _send();
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (running)
                    IconButton(
                      tooltip: 'Stop turn',
                      onPressed: () => c.interruptActive(),
                      icon: Icon(Icons.stop_circle_rounded, size: 30, color: colors.danger),
                    )
                  else
                    IconButton.filled(
                      tooltip: 'Send',
                      onPressed: canSend ? _send : null,
                      style: IconButton.styleFrom(backgroundColor: canSend ? colors.primary : colors.surfaceHigh, foregroundColor: canSend ? colors.onPrimary : colors.textFaint, minimumSize: const Size(40, 40)),
                      icon: Icon(_sending ? Icons.hourglass_top_rounded : Icons.arrow_upward_rounded, size: 21),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _toolChip(context, Icons.terminal_outlined, '/ commands', _showSlashSheet),
                    _toolChip(context, Icons.alternate_email_rounded, '@ files', () {
                      _text.text = '${_text.text}@';
                      _text.selection = TextSelection.collapsed(offset: _text.text.length);
                      _focus.requestFocus();
                      _onTextChanged();
                    }),
                    _toolChip(context, Icons.smart_toy_outlined, session?.agent ?? 'agent', () => showAgentSheet(context)),
                    _toolChip(context, Icons.memory_rounded, session?.model == null ? 'model' : '${session!.model!.id}${session.model!.variant != null && session.model!.variant != 'default' ? ' · ${session.model!.variant}' : ''}', () => showModelSheet(context)),
                    const SizedBox(width: 4),
                    _deliveryToggle(context, running),
                    if (status != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Pill(
                          label: status == 'delivered' ? 'delivered' : (status == 'sending' ? 'sending…' : (status == 'queued' ? 'queued${pendingCount > 0 ? ' ($pendingCount)' : ''}' : 'failed — tap to retry')),
                          color: status == 'failed' ? colors.danger : (status == 'queued' ? colors.warning : colors.success),
                          icon: status == 'sending' ? Icons.sync_rounded : (status == 'queued' ? Icons.cloud_upload_outlined : (status == 'failed' ? Icons.error_outline_rounded : Icons.check_rounded)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deliveryToggle(BuildContext context, bool running) {
    final colors = context.colors;
    Widget seg(String id, String label, IconData icon) {
      final on = _delivery == id;
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _delivery = id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(color: on ? colors.primarySoft : Colors.transparent, borderRadius: BorderRadius.circular(8), border: Border.all(color: on ? colors.primary : colors.border)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: on ? colors.primary : colors.textMuted),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: on ? colors.primary : colors.textMuted)),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(message: running ? 'Steer: interrupt after the current step' : 'Steer delivery', child: seg('steer', 'Steer', Icons.alt_route_rounded)),
          const SizedBox(width: 2),
          Tooltip(message: 'Queue: run after the current turn finishes', child: seg('queue', 'Queue', Icons.queue_rounded)),
        ],
      ),
    );
  }

  Widget _toolChip(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(999), border: Border.all(color: colors.border)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: colors.textMuted),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: colors.textMuted)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentChip(BuildContext context, PromptFile f, int index) {
    final colors = context.colors;
    final isImage = f.isImage && f.uri.startsWith('data:');
    final isAudio = f.isAudio || f.uri.endsWith('.m4a');
    final localPath = f.uri.startsWith('file://') ? Uri.parse(f.uri).toFilePath() : null;
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.fromLTRB(6, 4, 2, 4),
      decoration: BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(10), border: Border.all(color: colors.border)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isImage)
            GestureDetector(
              onTap: () {
                final bytes = base64Decode(f.uri.substring(f.uri.indexOf(',') + 1));
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => InteractiveImageViewer(bytes: bytes, title: f.name ?? 'Image')));
              },
              child: ClipRRect(borderRadius: BorderRadius.circular(6), child: SizedBox(width: 38, height: 38, child: PinchableImage(dataUrl: f.uri))),
            )
          else if (isAudio && localPath != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _playingPath == localPath ? 'Stop playback' : 'Play voice note',
              iconSize: 20,
              onPressed: () => _player.toggle(localPath),
              icon: Icon(_playingPath == localPath ? Icons.stop_rounded : Icons.play_arrow_rounded, color: colors.primary),
            )
          else
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(f.isAudio ? Icons.graphic_eq_rounded : (f.isImage ? Icons.image_outlined : Icons.description_outlined), size: 18, color: colors.primary)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(f.name ?? 'attachment', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.text)),
          ),
          if (isAudio && localPath != null && File(localPath).existsSync())
            TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 28), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: () {
                setState(() => _attachments.removeAt(index));
                AppScope.read(context).sendPrompt('Transcribe this voice note and answer it.', files: [f], sessionId: widget.sessionId);
              },
              child: const Text('Transcribe', style: TextStyle(fontSize: 11.5)),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 15,
            tooltip: 'Remove attachment',
            onPressed: () => setState(() => _attachments.removeAt(index)),
            icon: Icon(Icons.close_rounded, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

String _guessMime(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.png')) return 'image/png';
  if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
  if (n.endsWith('.webp')) return 'image/webp';
  if (n.endsWith('.gif')) return 'image/gif';
  if (n.endsWith('.m4a') || n.endsWith('.mp4')) return 'audio/mp4';
  if (n.endsWith('.mp3')) return 'audio/mpeg';
  if (n.endsWith('.wav')) return 'audio/wav';
  if (n.endsWith('.pdf')) return 'application/pdf';
  if (n.endsWith('.md')) return 'text/markdown';
  if (n.endsWith('.json')) return 'application/json';
  if (n.endsWith('.dart')) return 'text/x-dart';
  if (n.endsWith('.py')) return 'text/x-python';
  if (n.endsWith('.txt') || n.endsWith('.log')) return 'text/plain';
  return 'application/octet-stream';
}

// ── Sheets ────────────────────────────────────────────────────────────────

Future<void> showNewSessionSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final titleCtrl = TextEditingController();
  final promptCtrl = TextEditingController();
  var agent = c.activeSession?.agent ?? (c.agents.isNotEmpty ? c.agents.firstWhere((a) => a.id == 'build', orElse: () => c.agents.first).id : 'build');
  var sendFirst = false;
  if (!context.mounted) return;
  await showAppSheet<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHeader('New session', subtitle: 'Runs on the desktop in the current workspace'),
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title (optional)', hintText: 'What are we working on?', prefixIcon: Icon(Icons.title_rounded))),
            const SizedBox(height: 10),
            Text('AGENT', style: TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: colors.textFaint)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in c.agents.where((a) => a.mode != 'subagent' && !a.hidden))
                  ChoiceChip(label: Text(a.name.isEmpty ? a.id : a.name), selected: agent == a.id, onSelected: (_) => setS(() => agent = a.id)),
              ],
            ),
            if (c.agents.where((a) => a.id == agent).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(c.agents.firstWhere((a) => a.id == agent).description, style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.35))),
            const SizedBox(height: 10),
            TextField(controller: promptCtrl, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'First prompt (optional)', hintText: 'Ask HARVIS to do something…', prefixIcon: Icon(Icons.chat_bubble_outline_rounded))),
            const SizedBox(height: 6),
            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Send the prompt immediately', style: TextStyle(fontSize: 13.5)), value: sendFirst, onChanged: (v) => setS(() => sendFirst = v)),
            const SizedBox(height: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () async {
                final title = titleCtrl.text.trim();
                final prompt = promptCtrl.text.trim();
                Navigator.pop(ctx);
                final s = await c.newSession(title: title.isEmpty ? null : title, agent: agent);
                if (s != null && prompt.isNotEmpty && (sendFirst || title.isEmpty)) {
                  await c.sendPrompt(prompt, sessionId: s.id, agent: agent);
                }
              },
              icon: const Icon(Icons.add_comment_outlined, size: 18),
              label: const Text('Create session'),
            ),
          ],
        ),
      ),
    ),
  );
  titleCtrl.dispose();
  promptCtrl.dispose();
}

Future<void> showQuickPromptSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final promptCtrl = TextEditingController();
  await showAppSheet<void>(
    context,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader('Quick prompt', subtitle: 'Starts a new session and sends the prompt'),
          TextField(controller: promptCtrl, autofocus: true, minLines: 2, maxLines: 6, decoration: const InputDecoration(hintText: 'Ask HARVIS…')),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () async {
              final text = promptCtrl.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx);
              final s = await c.newSession();
              if (s != null) await c.sendPrompt(text, sessionId: s.id);
            },
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text('Send', style: TextStyle(color: colors.onPrimary)),
          ),
        ],
      ),
    ),
  );
  promptCtrl.dispose();
}

Future<void> showSessionOptions(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final s = c.activeSession;
  if (s == null) return;
  await showAppSheet<void>(
    context,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(s.displayTitle, subtitle: '${s.agent ?? 'build'} · ${s.model?.ref ?? 'default'} · ${s.id}'),
          _opt(ctx, Icons.memory_rounded, 'Model & variant', s.model?.ref ?? 'default', () => showModelSheet(context)),
          _opt(ctx, Icons.smart_toy_outlined, 'Agent', s.agent ?? 'build', () => showAgentSheet(context)),
          _opt(ctx, Icons.compress_rounded, 'Compact context', 'Summarize history to free context', () async {
            Navigator.pop(ctx);
            await c.compactActive();
          }),
          _opt(ctx, Icons.fork_right_rounded, 'Fork session', 'Branch a new session from this one', () async {
            Navigator.pop(ctx);
            await c.forkActive();
          }),
          _opt(ctx, Icons.redo_rounded, 'Redo last undo', c.canRedo ? 'Restore reverted turn' : 'Nothing to redo', c.canRedo ? () async {
            Navigator.pop(ctx);
            await c.redo();
          } : null),
          _opt(ctx, Icons.difference_outlined, 'Session changes', 'Files changed in this session', () async {
            Navigator.pop(ctx);
            await c.fetchSessionDiff();
            if (context.mounted) showSessionDiffSheet(context);
          }),
          _opt(ctx, Icons.description_outlined, 'Plan files', '.harvis/plans/*.md with approve / revise', () async {
            Navigator.pop(ctx);
            showPlansSheet(context);
          }),
          _opt(ctx, Icons.account_tree_outlined, 'Worktrees', 'Git worktrees for this project', () async {
            Navigator.pop(ctx);
            showWorktreesSheet(context);
          }),
          _opt(ctx, Icons.rule_rounded, 'Saved permissions', 'Always-allow rules on the desktop', () async {
            Navigator.pop(ctx);
            showSavedPermissionsSheet(context);
          }),
          _opt(ctx, Icons.ios_share_rounded, 'Export markdown', 'Share the full transcript', () async {
            Navigator.pop(ctx);
            final md = await c.exportMarkdown(s.id);
            if (md.isNotEmpty) await c.services.shareText(md, subject: s.displayTitle);
          }),
          _opt(ctx, Icons.data_object_rounded, 'Export JSON', 'Raw session export', () async {
            Navigator.pop(ctx);
            final js = await c.exportJson(s.id);
            if (js.isNotEmpty) await c.services.shareText(js, subject: '${s.displayTitle}.json');
          }),
          _opt(ctx, Icons.more_horiz_rounded, 'Rename, pin, archive, delete…', null, () {
            Navigator.pop(ctx);
            showSessionActionSheet(context, s);
          }),
          const SizedBox(height: 6),
        ],
      ),
    ),
  );
  if (colors.brightness == Brightness.dark) {}
}

Widget _opt(BuildContext ctx, IconData icon, String title, String? subtitle, VoidCallback? onTap) {
  final colors = ctx.colors;
  return ListTile(
    dense: true,
    enabled: onTap != null,
    leading: Icon(icon, size: 20, color: onTap == null ? colors.textFaint : colors.primary),
    title: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: onTap == null ? colors.textFaint : colors.text)),
    subtitle: subtitle == null ? null : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(ctx, size: 11.5, color: colors.textMuted)),
    trailing: onTap == null ? null : Icon(Icons.chevron_right_rounded, size: 18, color: colors.textMuted),
    onTap: onTap,
  );
}

Future<void> showSessionActionSheet(BuildContext context, SessionInfo session) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final pinned = c.settings.isPinned(session.id);
  await showAppSheet<void>(
    context,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(session.displayTitle, subtitle: session.id),
          ListTile(
            dense: true,
            leading: Icon(Icons.drive_file_rename_outline_rounded, color: colors.primary, size: 20),
            title: const Text('Rename'),
            onTap: () async {
              final ctrl = TextEditingController(text: session.title);
              final name = await showDialog<String>(
                context: ctx,
                builder: (d) => AlertDialog(
                  backgroundColor: colors.surface,
                  title: const Text('Rename session'),
                  content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(hintText: 'Session title')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(d, ctrl.text), child: const Text('Save')),
                  ],
                ),
              );
              ctrl.dispose();
              if (name != null && name.trim().isNotEmpty) await c.renameSession(session.id, name);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
          ListTile(
            dense: true,
            leading: Icon(pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded, color: colors.warning, size: 20),
            title: Text(pinned ? 'Unpin' : 'Pin to top'),
            onTap: () {
              c.togglePin(session.id);
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            dense: true,
            leading: Icon(Icons.archive_outlined, color: colors.primary, size: 20),
            title: Text(session.archived ? 'Unarchive' : 'Archive'),
            onTap: () {
              Navigator.pop(ctx);
              c.archiveSession(session.id, archived: !session.archived);
            },
          ),
          ListTile(
            dense: true,
            leading: Icon(Icons.fork_right_rounded, color: colors.primary, size: 20),
            title: const Text('Fork session'),
            onTap: () {
              Navigator.pop(ctx);
              if (c.activeSessionId != session.id) {
                c.openSession(session.id).then((_) => c.forkActive());
              } else {
                c.forkActive();
              }
            },
          ),
          ListTile(
            dense: true,
            leading: Icon(Icons.copy_rounded, color: colors.textMuted, size: 20),
            title: const Text('Copy session id'),
            onTap: () {
              Navigator.pop(ctx);
              copyWithToast(context, session.id, label: 'Session id copied');
            },
          ),
          const Divider(),
          ListTile(
            dense: true,
            leading: Icon(Icons.delete_outline_rounded, color: colors.danger, size: 20),
            title: Text('Delete session', style: TextStyle(color: colors.danger, fontWeight: FontWeight.w600)),
            onTap: () async {
              Navigator.pop(ctx);
              final ok = await confirmDialog(context, title: 'Delete session?', message: 'This removes "${session.displayTitle}" and its messages from the desktop. It cannot be undone.', confirm: 'Delete', destructive: true);
              if (ok == true) await c.deleteSession(session.id);
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> showArchivedSheet(BuildContext context) async {
  final c = AppScope.read(context);
  await showAppSheet<void>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader('Archived sessions', subtitle: '${c.archivedSessions.length} archived'),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              for (final s in c.archivedSessions)
                ListTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: Text(s.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(formatRelative(s.time.updated > 0 ? s.time.updated : s.time.created), style: const TextStyle(fontSize: 11.5)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(onPressed: () { Navigator.pop(ctx); c.archiveSession(s.id, archived: false); }, child: const Text('Restore')),
                      IconButton(onPressed: () { Navigator.pop(ctx); c.deleteSession(s.id); }, icon: const Icon(Icons.delete_outline_rounded)),
                    ],
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    c.openSession(s.id);
                  },
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> showAgentSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final current = c.activeSession?.agent;
  await showAppSheet<void>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHeader('Agent', subtitle: 'Primary agents and subagents configured on the desktop'),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              for (final a in c.agents)
                ListTile(
                  dense: true,
                  leading: Icon((a.mode == 'subagent' || a.mode == 'all') && a.id != 'build' && a.id != 'plan' ? Icons.account_tree_outlined : Icons.smart_toy_outlined, color: a.id == current ? colors.primary : colors.textMuted, size: 20),
                  title: Row(
                    children: [
                      Text(a.name.isEmpty ? a.id : a.name, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: colors.text)),
                      const SizedBox(width: 6),
                      Pill(label: a.mode, color: a.mode == 'subagent' ? colors.secondary : colors.primary),
                    ],
                  ),
                  subtitle: Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3)),
                  trailing: a.id == current ? Icon(Icons.check_circle_rounded, color: colors.primary, size: 19) : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (c.activeSessionId != null && a.mode != 'subagent') {
                      await c.setActiveAgent(a.id);
                    } else {
                      c.services.shareText('Agent ${a.id}: ${a.description}', subject: 'Agent');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Subagent "${a.id}" runs inside a session. Pick a primary agent for the chat.'), behavior: SnackBarBehavior.floating));
                      }
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> showModelSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final current = c.activeSession?.model;
  final selectedModel = ValueNotifier<ModelInfo?>(null);
  selectedModel.value = c.models.where((m) => m.id == current?.id).isNotEmpty ? c.models.firstWhere((m) => m.id == current?.id) : (c.models.isNotEmpty ? c.models.first : null);
  await showAppSheet<void>(
    context,
    builder: (ctx) => ValueListenableBuilder<ModelInfo?>(
      valueListenable: selectedModel,
      builder: (ctx, sel, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader('Model & variant', subtitle: c.models.isEmpty ? 'No models reported by the server' : '${c.models.length} models available'),
          if (sel != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('VARIANT · ${sel.name.isEmpty ? sel.id : sel.name}', style: TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: colors.textFaint)),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final v in sel.variants)
                        ChoiceChip(
                          label: Text(v),
                          selected: (current?.id == sel.id && (current?.variant ?? 'default') == v),
                          onSelected: (_) async {
                            Navigator.pop(ctx);
                            await _applyModelChoice(context, sel, v);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('Context ${sel.contextLimit > 0 ? sel.contextLimit : '—'} · output ${sel.outputLimit > 0 ? sel.outputLimit : '—'} · ${sel.providerID}', style: monoStyle(context, size: 11, color: colors.textMuted)),
                ],
              ),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                for (final m in c.models)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.memory_rounded, size: 20, color: m.id == sel?.id ? colors.primary : colors.textMuted),
                    title: Text(m.name.isEmpty ? m.id : m.name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text)),
                    subtitle: Text('${m.providerID}/${m.id}', style: monoStyle(context, size: 11, color: colors.textMuted)),
                    trailing: m.id == current?.id ? Icon(Icons.check_circle_rounded, color: colors.primary, size: 18) : null,
                    onTap: () => selectedModel.value = m,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  selectedModel.dispose();
}

Future<void> _applyModelChoice(BuildContext context, ModelInfo m, String variant) async {
  final c = AppScope.read(context);
  if (c.activeSessionId == null) return;
  await c.setActiveModel(m.ref(variant: variant));
}

Future<void> showChangeWorkspaceSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final ctrl = TextEditingController(text: c.workspace);
  final dirs = <String>{c.workspace, ...c.sessions.map((s) => s.directory).where((d) => d.isNotEmpty), ...c.profiles.map((p) => p.workspace).where((w) => w.isNotEmpty)}.toList();
  await showAppSheet<void>(
    context,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader('Workspace', subtitle: 'Directory the agent works in on the desktop'),
          TextField(controller: ctrl, autofocus: false, decoration: const InputDecoration(labelText: 'Directory path', prefixIcon: Icon(Icons.folder_open_rounded))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in dirs) ActionChip(label: Text(d, style: monoStyle(ctx, size: 11)), onPressed: () => ctrl.text = d),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () async {
              final dir = ctrl.text.trim();
              if (dir.isEmpty) return;
              Navigator.pop(ctx);
              await c.changeWorkspace(dir);
            },
            icon: const Icon(Icons.check_rounded, size: 18),
            label: Text('Use workspace', style: TextStyle(color: colors.onPrimary)),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
}

Future<void> showNotificationsSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  c.markNotificationsRead();
  await showAppSheet<void>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader('Notifications', subtitle: '${c.notifications.length} recent', trailing: c.notifications.isEmpty ? null : TextButton(onPressed: () { c.clearNotifications(); Navigator.pop(ctx); }, child: const Text('Clear'))),
        if (c.notifications.isEmpty)
          Padding(padding: const EdgeInsets.all(24), child: Text('Nothing yet. Turn completions, approvals and questions show up here.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted, fontSize: 13))),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              for (final n in c.notifications)
                ListTile(
                  dense: true,
                  leading: Icon(switch (n.kind) { 'permission' => Icons.shield_outlined, 'question' => Icons.help_outline_rounded, 'complete' => Icons.task_alt_rounded, 'offline' => Icons.cloud_off_rounded, _ => Icons.notifications_none_rounded }, size: 20, color: n.kind == 'permission' ? colors.warning : colors.primary),
                  title: Text(n.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text)),
                  subtitle: Text('${n.body}\n${formatRelative(n.time.millisecondsSinceEpoch)}', style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3)),
                  onTap: n.sessionId == null ? null : () {
                    Navigator.pop(ctx);
                    c.openSession(n.sessionId!);
                  },
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> showSessionDiffSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  await showAppSheet<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        var side = false;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader('Session changes', subtitle: '${c.sessionDiffs.length} file${c.sessionDiffs.length == 1 ? '' : 's'} · worktree diff', trailing: IconButton(tooltip: 'Side-by-side', icon: const Icon(Icons.compare_arrows_rounded), onPressed: () => setS(() => side = !side))),
            if (c.sessionDiffs.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('No file changes recorded in this session.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted))),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                children: [
                  for (final d in c.sessionDiffs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(d.file, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(ctx, size: 12, weight: FontWeight.w700))),
                              Text('+${d.additions}', style: monoStyle(ctx, size: 11.5, color: colors.success)),
                              const SizedBox(width: 5),
                              Text('-${d.deletions}', style: monoStyle(ctx, size: 11.5, color: colors.danger)),
                              const SizedBox(width: 6),
                              Pill(label: d.status, color: colors.textMuted),
                            ],
                          ),
                          const SizedBox(height: 5),
                          DiffView(patch: d.patch, sideBySide: side),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showSavedPermissionsSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  await c.fetchSavedPermissions();
  if (!context.mounted) return;
  await showAppSheet<void>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader('Saved permissions', subtitle: 'Always-allow rules remembered by the desktop'),
        if (c.savedPermissions.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('No saved rules yet.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted))),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              for (final p in c.savedPermissions)
                ListTile(
                  dense: true,
                  leading: Icon(Icons.verified_user_outlined, size: 20, color: colors.success),
                  title: Text(p.action, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                  subtitle: Text('${p.resource}${p.effect == null ? '' : ' · ${p.effect}'}', style: monoStyle(ctx, size: 11.5, color: colors.textMuted)),
                  trailing: IconButton(tooltip: 'Revoke', icon: Icon(Icons.delete_outline_rounded, color: colors.danger, size: 20), onPressed: () { c.deleteSavedPermission(p.id); Navigator.pop(ctx); }),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> showWorktreesSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  c.refreshWorktrees();
  final branchCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  await showAppSheet<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader('Worktrees', subtitle: 'Isolated git checkouts on the desktop'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: TextField(controller: branchCtrl, decoration: const InputDecoration(labelText: 'Branch (optional)', isDense: true, prefixIcon: Icon(Icons.call_split_rounded, size: 18)))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name (optional)', isDense: true, prefixIcon: Icon(Icons.label_outline_rounded, size: 18)))),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await c.createWorktree(branch: branchCtrl.text.trim().isEmpty ? null : branchCtrl.text.trim(), name: nameCtrl.text.trim().isEmpty ? null : nameCtrl.text.trim());
                      branchCtrl.clear();
                      nameCtrl.clear();
                      if (ctx.mounted) setS(() {});
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Create worktree'),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: c.worktrees.isEmpty
                ? Padding(padding: const EdgeInsets.all(20), child: Text('No worktrees found${c.activeSession?.projectID.isEmpty ?? true ? ' (open a session first)' : ''}.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted)))
                : ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    children: [
                      for (final w in c.worktrees)
                        ListTile(
                          dense: true,
                          leading: Icon(Icons.account_tree_outlined, size: 20, color: colors.primary),
                          title: Text(w.directory.split('/').last, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                          subtitle: Text('${w.directory}${w.strategy == null ? '' : ' · ${w.strategy}'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(ctx, size: 11, color: colors.textMuted)),
                          trailing: IconButton(
                                  tooltip: 'Remove worktree',
                                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: colors.danger),
                                  onPressed: () async {
                                    final ok = await confirmDialog(context, title: 'Remove worktree?', message: w.directory, confirm: 'Remove', destructive: true);
                                    if (ok == true) {
                                      await c.removeWorktree(w.directory, force: true);
                                      if (ctx.mounted) setS(() {});
                                    }
                                  },
                                ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
  );
  branchCtrl.dispose();
  nameCtrl.dispose();
}

Future<void> showPlansSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final t = c.transport;
  final colors = context.colors;
  var entries = <FsEntry>[];
  String? error;
  try {
    if (t != null) {
      final all = await t.listFs('.harvis/plans', directory: c.workspace);
      entries = all.where((e) => !e.isDir && e.path.endsWith('.md')).toList();
    }
  } catch (e) {
    error = '$e';
  }
  if (!context.mounted) return;
  await showAppSheet<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader('Plan files', subtitle: '.harvis/plans/*.md in ${c.workspace}'),
          if (error != null) Padding(padding: const EdgeInsets.all(16), child: Text('Could not list plans: $error', style: TextStyle(color: colors.textMuted, fontSize: 12.5))),
          Flexible(
            child: entries.isEmpty
                ? Padding(padding: const EdgeInsets.all(22), child: Text('No plan files yet. Switch to the Plan agent and ask for a plan; finished plans land in .harvis/plans/.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted, fontSize: 13, height: 1.4)))
                : ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    children: [
                      for (final e in entries)
                        ListTile(
                          dense: true,
                          leading: Icon(Icons.description_outlined, size: 20, color: colors.secondary),
                          title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                          subtitle: Text(e.path, style: monoStyle(ctx, size: 11, color: colors.textMuted)),
                          trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                          onTap: () async {
                            String body;
                            try {
                              body = t == null ? '' : await t.readFs(e.path, directory: c.workspace);
                            } catch (err) {
                              body = 'Could not read plan: $err';
                            }
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            if (context.mounted) showPlanViewer(context, e.path, body);
                            setS(() {});
                          },
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
  );
}

Future<void> showPlanViewer(BuildContext context, String path, String body) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final sessionId = c.activeSessionId;
  final reviseCtrl = TextEditingController();
  await showAppSheet<void>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(path.split('/').last, subtitle: path),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Panel(child: MarkdownBlock(body)),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(controller: reviseCtrl, minLines: 1, maxLines: 3, decoration: const InputDecoration(hintText: 'What should change? (for Revise)', isDense: true, prefixIcon: Icon(Icons.edit_outlined, size: 18))),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final msg = reviseCtrl.text.trim();
                        if (msg.isEmpty) return;
                        Navigator.pop(ctx);
                        if (sessionId == null) {
                          c.notifyUser('Revise plan', 'Open a session, then send: Revise $path: $msg');
                        } else if (c.phase == ConnectionPhase.ready) {
                          await c.sendPrompt('Revise the plan in $path: $msg', sessionId: sessionId);
                        }
                      },
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text('Revise'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: colors.success, foregroundColor: Colors.black),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        if (sessionId == null) {
                          c.notifyUser('Approve plan', 'Open a session, then send: Approve $path');
                        } else if (c.phase == ConnectionPhase.ready) {
                          await c.sendPrompt('Approve the plan in $path. Proceed with implementation.', sessionId: sessionId);
                        }
                      },
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Approve'),
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  c.notifyUser('Plan closed', 'No changes sent for $path');
                },
                child: Text('Cancel', style: TextStyle(color: colors.textMuted)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  reviseCtrl.dispose();
}
