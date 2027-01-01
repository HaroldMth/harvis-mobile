import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import 'indicators.dart';
import '../protocol/models.dart';
import '../services/audio.dart';
import '../state/chat_search.dart';
import '../state/controller.dart';
import '../state/turn_presenter.dart';
import 'builtin_keyboard.dart';
import 'desktop.dart';
import 'files.dart';
import 'harvis_icons.dart';
import 'settings.dart';
import 'terminal.dart';
import 'timeline.dart';
import 'widgets.dart';
import 'chat_style.dart';
import 'rich_cards.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'menu.dart';

class _ShellScope extends InheritedWidget {
  final VoidCallback openSessions;
  final VoidCallback openSessionOptions;
  final VoidCallback goHome;
  final ValueChanged<bool> setBuiltinKeyboardOpen;
  final void Function(String? sessionId) openChat;
  final void Function(int tab) selectTab;
  final ValueListenable<int> keyboardDismiss;

  const _ShellScope({
    required this.openSessions,
    required this.openSessionOptions,
    required this.goHome,
    required this.setBuiltinKeyboardOpen,
    required this.openChat,
    required this.selectTab,
    required this.keyboardDismiss,
    required super.child,
  });

  static _ShellScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ShellScope>();

  @override
  bool updateShouldNotify(_ShellScope oldWidget) => false;
}

/// Main shell: sessions drawer/sidebar, Home <-> Chat stage, and bottom
/// navigation for Files, Terminal, Desktop and Settings.
class ChatShell extends StatefulWidget {
  const ChatShell({super.key});
  static void setBuiltinKeyboardOpen(BuildContext context, bool open) {
    _ShellScope.maybeOf(context)?.setBuiltinKeyboardOpen(open);
  }
  static ValueListenable<int>? keyboardDismissOf(BuildContext context) =>
      _ShellScope.maybeOf(context)?.keyboardDismiss;
  @override
  State<ChatShell> createState() => _ChatShellState();
}

class _ChatShellState extends State<ChatShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _tab = 0;
  final Set<int> _visited = {0};
  late bool _showHome;
  String? _lastObservedSessionId;
  bool _builtinKeyboardOpen = false;
  final ValueNotifier<int> _kbDismiss = ValueNotifier<int>(0);
  HarvController? _ctrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = AppScope.read(context);
    if (_ctrl != c) {
      _ctrl?.removeListener(_onController);
      _ctrl = c;
      _ctrl!.addListener(_onController);
      _lastObservedSessionId = c.activeSessionId;
      _showHome = c.activeSessionId == null;
    }
  }

  @override
  void dispose() {
    _ctrl?.removeListener(_onController);
    _kbDismiss.dispose();
    super.dispose();
  }

  /// Android back: collapse the built-in keyboard first, then leave the
  /// current tab for Home, and only exit the app from the Home tab.
  void _onBack() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
      return;
    }
    if (_builtinKeyboardOpen) {
      _kbDismiss.value++;
      setState(() => _builtinKeyboardOpen = false);
      return;
    }
    if (_tab != 0) {
      _setTab(0);
      return;
    }
    if (!_showHome) {
      setState(() => _showHome = true);
      return;
    }
    SystemNavigator.pop();
  }

  void _onController() {
    final c = _ctrl;
    if (c == null || !mounted) return;
    bool dirty = false;
    if (c.chatRequested) {
      c.chatRequested = false;
      _tab = 0;
      _showHome = false;
      dirty = true;
    }
    if (c.requestedTab != null) {
      final t = c.requestedTab!;
      c.consumeTabRequest();
      if (t != _tab) {
        _tab = t;
        _visited.add(t);
        _builtinKeyboardOpen = false;
        dirty = true;
      }
    }
    if (c.activeSessionId != _lastObservedSessionId) {
      _lastObservedSessionId = c.activeSessionId;
      if (c.activeSessionId != null && _showHome) {
        _showHome = false;
        dirty = true;
      }
    }
    if (dirty) setState(() {});
  }

  void _setTab(int i) {
    HapticFeedback.selectionClick();
    if (i == 0 && _tab == 0) {
      setState(() {
        _showHome = !_showHome;
        _builtinKeyboardOpen = false;
      });
      return;
    }
    setState(() {
      _tab = i;
      _visited.add(i);
      _builtinKeyboardOpen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.read(context);
    final colors = context.colors;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final sysKb = MediaQuery.viewInsetsOf(context).bottom > 80;
    final hideNav = sysKb || _builtinKeyboardOpen;

    final pages = <Widget>[
      ChatStyle(child: ChatPane(
        showHome: _showHome,
        onGoHome: () => setState(() {
          _showHome = true;
          _builtinKeyboardOpen = false;
        }),
        onEnterChat: () => setState(() => _showHome = false),
      )),
      const FilesPage(),
      const TerminalPage(),
      const DesktopPage(),
      const SettingsPage(),
    ];

    final body = IndexedStack(
      index: _tab,
      children: [
        for (var i = 0; i < pages.length; i++)
          TickerMode(
            enabled: i == _tab,
            child: _visited.contains(i) ? pages[i] : const SizedBox.shrink(),
          ),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: _ShellScope(
      keyboardDismiss: _kbDismiss,
      openSessions: () => _scaffoldKey.currentState?.openDrawer(),
      openSessionOptions: () => showSessionOptions(context),
      goHome: () => setState(() {
        _tab = 0;
        _showHome = true;
        _builtinKeyboardOpen = false;
      }),
      openChat: (sid) {
        if (sid != null) c.openSession(sid);
        setState(() {
          _tab = 0;
          _showHome = false;
        });
      },
      setBuiltinKeyboardOpen: (open) {
        if (_builtinKeyboardOpen != open && mounted) {
          setState(() => _builtinKeyboardOpen = open);
        }
      },
      selectTab: _setTab,
      child: Scaffold(
        key: _scaffoldKey,
        // The status bar and dock strips follow the chat's colour on that tab.
        backgroundColor: _tab == 0 ? ChatStyle.colorsOf(context).background : colors.background,
        drawer: wide ? null : const Drawer(width: 270, child: SafeArea(child: SessionsSidebar())),
        body: SafeArea(
          bottom: false,
          child: Row(
            children: [
              if (wide && _tab == 0)
                Container(
                  width: 270,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border(right: BorderSide(color: colors.border)),
                  ),
                  child: const SessionsSidebar(),
                ),
              Expanded(child: body),
            ],
          ),
        ),
        bottomNavigationBar: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: hideNav
              ? const SizedBox.shrink()
              : SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: ListenableBuilder(
                      listenable: c,
                      builder: (_, __) => _CapsuleDock(
                        selectedIndex: _tab,
                        unreadNotifications: c.unreadNotifications,
                        onSelected: _setTab,
                      ),
                    ),
                  ),
                ),
        ),
      ),
      ),
    );
  }
}

class _CapsuleDock extends StatelessWidget {
  final int selectedIndex;
  final int unreadNotifications;
  final ValueChanged<int> onSelected;

  const _CapsuleDock({
    required this.selectedIndex,
    required this.unreadNotifications,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const items = <({String icon, String label})>[
      (icon: 'chat', label: 'Chat'),
      (icon: 'folder', label: 'Files'),
      (icon: 'terminal', label: 'Terminal'),
      (icon: 'desktop', label: 'Desktop'),
      (icon: 'sliders', label: 'Settings'),
    ];
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: colors.border),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 6))],
          ),
          child: Row(children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(child: _DockItem(icon: items[i].icon, label: items[i].label, selected: selectedIndex == i, badgeCount: i == 0 ? unreadNotifications : 0, onTap: () => onSelected(i))),
            ],
          ]),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  final String icon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _DockItem({required this.icon, required this.label, required this.selected, required this.badgeCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = selected ? colors.text : colors.textMuted;
    // Pops once each time the tab becomes selected.
    Widget glyph = TweenAnimationBuilder<double>(
      key: ValueKey(selected),
      tween: Tween(begin: selected ? 0 : 1, end: 1),
      duration: const Duration(milliseconds: 700),
      builder: (_, t, child) => Transform.scale(scale: 1 + 0.25 * math.sin(math.pi * t) * (1 - t), child: child),
      child: HarvIcon(icon, size: 20, color: selected ? colors.secondary : colors.textMuted),
    );
    if (badgeCount > 0) {
      glyph = Badge(backgroundColor: const Color(0xFFF0555A), textColor: Colors.white, label: Text(badgeCount > 9 ? '9+' : '$badgeCount'), child: glyph);
    }
    return Semantics(
      selected: selected,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(color: selected ? colors.surfaceHigh : colors.surfaceHigh.withValues(alpha: 0), borderRadius: BorderRadius.circular(20)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                glyph,
                const SizedBox(height: 2),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: fg))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sessions list: search, new session, active/archived sessions with
/// rename/pin/archive/delete actions, workspace switcher.
final TextEditingController _searchText = TextEditingController();

class SessionsSidebar extends StatelessWidget {
  const SessionsSidebar({super.key});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final list = c.visibleSessions;
    void closeDrawer() {
      if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) Navigator.of(context).pop();
    }

    final scope = _ShellScope.maybeOf(context);
    final host = c.isSandbox ? 'Sandbox simulator' : (c.serverInfo?.hostname ?? c.profile?.name ?? 'HARVIS');
    Widget heading(String text) => Padding(padding: const EdgeInsets.fromLTRB(10, 12, 10, 4), child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.text)));
    return ColoredBox(
      color: colors.brightness == Brightness.dark ? const Color(0xFF1F1F1F) : const Color(0xFFF1EFEB),
      child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HarvMenuItem(label: 'HARVIS', onTap: closeDrawer),
        HarvMenuItem(icon: LucideIcons.squarePen, label: 'New', onTap: c.phase == ConnectionPhase.ready ? () => showNewSessionSheet(context) : null),
        TextField(
          controller: _searchText,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Search',
            filled: false,
            isDense: true,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            prefixIcon: Icon(LucideIcons.search, size: 18, color: colors.text),
            prefixIconConstraints: const BoxConstraints(minWidth: 40),
            suffixIcon: c.sessionSearch.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(LucideIcons.x, size: 16), onPressed: () { _searchText.clear(); c.refreshSessions(search: ''); }),
          ),
          onChanged: (v) => c.refreshSessions(search: v),
        ),
        HarvMenuItem(icon: LucideIcons.house, label: 'Home', onTap: () { closeDrawer(); scope?.goHome(); }),
        HarvMenuItem(icon: LucideIcons.monitor, label: 'Desktop control', onTap: () => showDesktopControlSheet(context)),
        HarvMenuItem(icon: LucideIcons.folderOpen, label: c.workspace, onTap: () => showChangeWorkspaceSheet(context), trailing: Icon(LucideIcons.arrowLeftRight, size: 14, color: colors.textMuted)),
        if (c.profiles.length > 1) ...[
          heading('Computers'),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 92),
            child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
              for (final p in c.profiles)
                HarvMenuItem(icon: p.isSandbox ? LucideIcons.flaskConical : LucideIcons.laptop, label: p.name, selected: p.id == c.profile?.id, onTap: () { if (p.id != c.profile?.id) c.switchProfile(p.id); }),
            ]),
          ),
        ],
        Row(children: [
          Expanded(child: heading('Sessions')),
          IconButton(tooltip: 'Refresh', icon: Icon(LucideIcons.rotateCw, size: 16, color: colors.textMuted), onPressed: c.sessionsLoading ? null : c.refreshSessions),
        ]),
        Expanded(
          child: c.sessionsLoading && list.isEmpty
              ? const Center(child: HarvSpinner())
              : list.isEmpty
                  ? EmptyState(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: c.sessions.isEmpty ? 'No sessions yet' : 'No matches',
                      subtitle: c.sessions.isEmpty ? 'Start a new session to talk to HARVIS on your desktop.' : 'Try a different search.',
                      action: c.phase == ConnectionPhase.ready ? FilledButton.icon(onPressed: () => showNewSessionSheet(context), icon: const Icon(Icons.add_rounded), label: const Text('New session')) : null,
                    )
                  : RefreshIndicator(
                      onRefresh: () => c.refreshSessions(),
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                        itemCount: list.length,
                        itemBuilder: (ctx, i) => Dismissible(
                          key: ValueKey(list[i].id),
                          background: Container(alignment: Alignment.centerLeft, padding: const EdgeInsets.only(left: 16), child: Icon(Icons.push_pin_rounded, color: colors.warning)),
                          secondaryBackground: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 16), child: Icon(Icons.archive_outlined, color: colors.secondary)),
                          confirmDismiss: (d) async {
                            if (d == DismissDirection.startToEnd) {
                              c.togglePin(list[i].id);
                            } else {
                              final id = list[i].id;
                              c.archiveSession(id, archived: true);
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: const Text('Session archived'),
                                action: SnackBarAction(label: 'Undo', onPressed: () => c.archiveSession(id, archived: false)),
                              ));
                            }
                            return false;
                          },
                          child: _SessionRow(session: list[i]),
                        ),
                      ),
                    ),
        ),
        if (c.archivedSessions.isNotEmpty) HarvMenuItem(icon: LucideIcons.archive, label: 'Archived (${c.archivedSessions.length})', onTap: () => showArchivedSheet(context)),
        HarvMenuItem(
          leading: CircleAvatar(radius: 11, backgroundColor: colors.secondary, child: Text(host.isEmpty ? 'H' : host[0].toUpperCase(), style: TextStyle(fontSize: 11, color: colors.background))),
          label: host,
          onTap: () { closeDrawer(); scope?.selectTab(4); },
          trailing: Icon(LucideIcons.settings, size: 16, color: colors.textMuted),
        ),
      ],
    )));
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
    final plan = (session.agent ?? 'build') == 'plan';
    return HarvMenuItem(
      selected: active,
      label: session.displayTitle,
      below: Wrap(spacing: 4, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (pinned) Icon(LucideIcons.pin, size: 11, color: colors.warning),
        Text(formatRelative(session.time.updated > 0 ? session.time.updated : session.time.created), style: TextStyle(fontSize: 12, color: colors.textMuted)),
        if (perms > 0) Pill(label: '$perms approval${perms == 1 ? '' : 's'}', color: colors.warning),
        if (forms > 0) Pill(label: 'question', color: colors.secondary),
      ]),
      leading: running
          ? SizedBox.square(dimension: 16, child: HarvSpinner(color: colors.text))
          : Icon(plan ? LucideIcons.clipboardList : LucideIcons.hammer, size: 16, color: colors.textMuted, semanticLabel: plan ? 'Plan' : 'Build'),
      onTap: () {
        final scope = _ShellScope.maybeOf(context);
        if (scope == null) {
          c.openSession(session.id);
        } else {
          scope.openChat(session.id);
        }
        if (scope != null && Scaffold.of(context).hasDrawer) Navigator.of(context).pop();
      },
      onLongPress: () => showSessionActionSheet(context, session),
      trailing: IconButton(tooltip: 'Session actions', visualDensity: VisualDensity.compact, icon: Icon(LucideIcons.ellipsis, size: 16, color: colors.textMuted), onPressed: () => showSessionActionSheet(context, session)),
    );
  }
}

/// The chat view: animated Home <-> Chat stage, compact header, timeline,
/// pending cards, dock composer.
class ChatPane extends StatefulWidget {
  final bool showHome;
  final VoidCallback? onGoHome;
  final VoidCallback? onEnterChat;
  const ChatPane({super.key, this.showHome = false, this.onGoHome, this.onEnterChat});
  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey<_ComposerState> _composerKey = GlobalKey<_ComposerState>();
  String? _lastSession;
  int _lastCount = 0;
  int _lastStreamChars = 0;
  bool _scrollScheduled = false;
  bool _userScrolledUp = false;
  bool _showJumpDown = false;
  bool _showSearch = false;
  String _chatQuery = '';
  ChatSearchFilter _chatFilter = ChatSearchFilter.all;
  final TextEditingController _chatSearchCtrl = TextEditingController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _maybeScroll(bool force) {
    if (_scrollScheduled) return;
    if (!force && _scroll.hasClients) {
      final p = _scroll.position;
      if (p.maxScrollExtent - p.pixels > 160) return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      if (force) {
        _scroll.jumpTo(p.maxScrollExtent);
      } else if (!p.isScrollingNotifier.value && !_userScrolledUp) {
        _scroll.animateTo(
          p.maxScrollExtent,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _jumpToDiff(String file) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => FilesPage(initialFile: file, initialTab: 1)));
  }

  void _showContextSheet(BuildContext context, HarvController c, ContextUsage? usage) {
    final colors = context.colors;
    showAppSheet<void>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetHeader(
            'Context window',
            subtitle: usage != null && usage.hasData ? '${usage.used} / ${usage.limit} tokens' : 'Session status',
          ),
          ListTile(
            leading: Icon(Icons.compress_rounded, color: colors.primary),
            title: const Text('Compact context'),
            subtitle: const Text('Summarize conversation history'),
            onTap: () async {
              Navigator.pop(ctx);
              await c.compactActive();
            },
          ),
          ListTile(
            leading: Icon(Icons.add_comment_outlined, color: colors.primary),
            title: const Text('New session'),
            subtitle: const Text('Start a fresh context window'),
            onTap: () async {
              Navigator.pop(ctx);
              await showNewSessionSheet(context);
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _toggleTts(HarvController c) {
    if (c.services.isSpeaking.value) {
      c.services.stopSpeaking();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stopped speaking'), duration: Duration(milliseconds: 1100), behavior: SnackBarBehavior.floating));
      return;
    }
    final next = !c.settings.autoPlayTts;
    c.settings.setAutoPlayTts(next);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(next ? 'Spoken replies enabled' : 'Spoken replies muted'),
        duration: const Duration(milliseconds: 1200),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final sid = c.activeSessionId;
    final session = c.activeSession;
    final turns = sid == null ? const <TimelineTurn>[] : c.turnsFor(sid);
    final visibleTurns = filterTurns(turns, _chatQuery, _chatFilter);
    final showHome = widget.showHome;

    final tailLen = turns.isNotEmpty && turns.last is AssistantTurn
        ? (turns.last as AssistantTurn).fullText.length + (turns.last as AssistantTurn).toolSteps.length * 16
        : 0;

    if (sid != _lastSession) { _showJumpDown = false; _lastSession = sid;
      _lastCount = turns.length;
      _lastStreamChars = tailLen;
      _userScrolledUp = false;
      if (sid != null) _maybeScroll(true);
    } else if (turns.length != _lastCount || (sid != null && c.isRunning(sid) && tailLen != _lastStreamChars)) {
      final grew = turns.length != _lastCount;
      _lastCount = turns.length;
      _lastStreamChars = tailLen;
      if (!_userScrolledUp) _maybeScroll(grew && turns.length <= 2);
    }

    final pendingPerms = c.permissions.where((p) => sid == null || p.sessionID == sid || p.sessionID.isEmpty).toList();
    final pendingForms = c.forms.where((f) => sid == null || f.sessionID == sid || f.sessionID.isEmpty).toList();
    final narrow = MediaQuery.sizeOf(context).width < 900;
    final scope = _ShellScope.maybeOf(context);
    final usage = c.contextUsage;
    final frac = usage != null && usage.limit > 0 ? (usage.used / usage.limit).clamp(0.0, 1.0) : 0.0;
    final ctxText = usage != null && usage.hasData
        ? '${(usage.used / 1000).toStringAsFixed(0)}k / ${(usage.limit / 1000).toStringAsFixed(0)}k'
        : '';

    final chatView = Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                if (widget.onGoHome != null && !narrow) ...[
                  _TopCircleButton(
                    tooltip: 'Home',
                    icon: Icons.chevron_left_rounded,
                    onPressed: widget.onGoHome!,
                  ),
                  const SizedBox(width: 6),
                ],
                if (scope != null && narrow && !showHome) ...[
                  _TopCircleButton(
                    tooltip: 'Sessions',
                    icon: Icons.menu_rounded,
                    onPressed: scope.openSessions,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: sid == null
                      ? Text(
                          'HARVIS',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: colors.text),
                        )
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => showSessionOptions(context),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                session?.displayTitle ?? 'Session',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: colors.text),
                              ),
                              const SizedBox(height: 1),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _showContextSheet(context, c, usage),
                                child: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 5,
                                  runSpacing: 2,
                                  children: [
                                    if (c.isSandbox)
                                      Pill(label: 'Sandbox', color: colors.secondary),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _dot(c.eventConnected ? colors.success : colors.warning),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            '${c.isOffline ? 'offline' : (c.eventConnected ? 'live' : 'reconnecting')}${ctxText.isNotEmpty ? ' · $ctxText' : ''}',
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
                            ],
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (sid != null && usage != null && usage.hasData)
                        IconButton(
                          tooltip: 'Context $ctxText',
                          onPressed: () => _showContextSheet(context, c, usage),
                          icon: SizedBox.square(dimension: 18, child: CircularProgressIndicator(value: frac.toDouble(), strokeWidth: 3, backgroundColor: colors.border, color: frac > 0.85 ? colors.danger : (frac > 0.65 ? colors.warning : colors.secondary))),
                        ),
                      if (sid != null)
                        IconButton(
                          tooltip: _showSearch ? 'Close chat search' : 'Search this chat',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          icon: Icon(LucideIcons.search, size: 18, color: _showSearch ? colors.primary : colors.text),
                          onPressed: () => setState(() {
                            _showSearch = !_showSearch;
                            if (!_showSearch) {
                              _chatSearchCtrl.clear();
                              _chatQuery = '';
                              _chatFilter = ChatSearchFilter.all;
                            }
                          }),
                        ),
                      if (sid != null) IconButton( tooltip: 'Agent Terminal',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          icon: HarvIcon('terminal', size: 19, color: colors.text),
                          onPressed: () => c.openAgentTerminal(sid),
                        ),
                      ListenableBuilder(
                        listenable: Listenable.merge([c.settings, c.services.isSpeaking]),
                        builder: (_, __) {
                          final speaking = c.services.isSpeaking.value;
                          final on = c.settings.autoPlayTts || speaking;
                          return IconButton(
                            tooltip: speaking ? 'Stop speaking' : (c.settings.autoPlayTts ? 'Spoken replies: ON' : 'Spoken replies: OFF'),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                              size: 19,
                              color: on ? colors.primary : colors.textMuted,
                            ),
                            onPressed: () => _toggleTts(c),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: sid == null ? 'Notifications' : 'Session actions', visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                        padding: EdgeInsets.zero,
                        icon: HarvIcon('more', size: 19, color: colors.text),
                        onPressed: sid == null ? () => showNotificationsSheet(context) : () => showSessionOptions(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          
          if (_showSearch && sid != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _chatSearchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search this chat…',
                      prefixIcon: const Icon(LucideIcons.search, size: 17),
                      suffixIcon: _chatQuery.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(LucideIcons.x, size: 16), onPressed: () { _chatSearchCtrl.clear(); setState(() => _chatQuery = ''); }),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _chatQuery = v),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final f in const [
                        (ChatSearchFilter.all, 'All'),
                        (ChatSearchFilter.files, 'Files'),
                        (ChatSearchFilter.commands, 'Commands'),
                        (ChatSearchFilter.errors, 'Errors'),
                      ])
                        ChoiceChip(
                          label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                          selected: _chatFilter == f.$1,
                          onSelected: (_) => setState(() => _chatFilter = f.$1),
                        ),
                    ],
                  ),
                ],
              ),
            ),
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
            child: Stack(
              children: [
                sid == null
                    ? const EmptyState(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'No active session',
                        subtitle: 'Open a session from Home or the menu.',
                      )
                    : RefreshIndicator(
                        onRefresh: c.refreshActiveSession,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            // Ignore sideways scrolls inside code blocks and tables.
                            if (n.depth != 0) return false;
                            final dist = n.metrics.maxScrollExtent - n.metrics.pixels;
                            final shouldShow = dist > 90;
                            if (shouldShow != _showJumpDown && mounted) {
                              setState(() => _showJumpDown = shouldShow);
                            }
                            if (dist < 40) _userScrolledUp = false;
                            if (n is UserScrollNotification) {
                              _userScrolledUp = n.direction == ScrollDirection.idle ? _userScrolledUp : (dist > 140);
                            }
                            return false;
                          },
                          child: ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                            itemCount: visibleTurns.isEmpty ? 1 : visibleTurns.length,
                            itemBuilder: (ctx, i) {
                              if (visibleTurns.isEmpty) {
                                if (c.messagesLoading(sid)) {
                                  return const Padding(
                                    padding: EdgeInsets.all(30),
                                    child: Center(child: HarvSpinner()),
                                  );
                                }
                                if (turns.isNotEmpty && (_chatQuery.isNotEmpty || _chatFilter != ChatSearchFilter.all)) {
                                  return EmptyState(
                                    icon: Icons.search_off_rounded,
                                    title: 'No matching turns',
                                    subtitle: 'Try a different search or filter.',
                                  );
                                }
                                return EmptyState(
                                  icon: Icons.waving_hand_outlined,
                                  title: 'Start the conversation',
                                  subtitle: 'Send a prompt below. The agent runs on ${c.serverInfo?.hostname ?? 'your desktop'} in ${c.workspace}.',
                                );
                              }
                              final t = visibleTurns[i];
                              return TurnTile(
                                key: ValueKey('${sid}_${t.id}'),
                                turn: t,
                                sessionId: sid,
                                onJumpDiff: _jumpToDiff,
                                onEditResend: (text) => _composerKey.currentState?.setDraftText(text),
                              );
                            },
                          ),
                        ),
                      ),
                if (_showJumpDown && sid != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Material(
                        color: context.colors.surfaceRaised,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            _userScrolledUp = false;
                            _maybeScroll(true);
                          },
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(LucideIcons.arrowDown, size: 18, color: context.colors.text),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (sid != null && c.sessionDiffs.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: ChangesPill(
                  files: c.sessionDiffs.length,
                  added: c.sessionDiffs.fold<int>(0, (n, d) => n + d.additions),
                  removed: c.sessionDiffs.fold<int>(0, (n, d) => n + d.deletions),
                  label: 'in session',
                  onTap: () => showSessionDiffSheet(context),
                ),
              ),
            ),
          if (pendingPerms.isNotEmpty || pendingForms.isNotEmpty || c.inbox.isNotEmpty || (sid != null && c.resolvedPermissions.isNotEmpty))
            _PendingStrip(sessionId: sid),
          if (sid != null)
            _Composer(key: _composerKey, sessionId: sid)
          else
            const _NewSessionComposer(),
        ],
      ),
    );

    return ClipRect(child: Stack( children: [ chatView,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => SlideTransition(
            position: Tween<Offset>(begin: const Offset(-1, 0), end: Offset.zero).animate(anim),
            child: child,
          ),
          child: showHome
              ? _HomePane(
                  key: const ValueKey('home_pane'),
                  visible: true,
                  onOpenSession: (id) {
                    c.openSession(id);
                    widget.onEnterChat?.call();
                  },
                  onOpenQuickPrompt: () => showQuickPromptSheet(context),
                )
              : const SizedBox.shrink(key: ValueKey('home_hidden')), ), ], ));
  }

  Widget _dot(Color col) => Container(width: 7, height: 7, decoration: BoxDecoration(color: col, shape: BoxShape.circle));
}

class _TopCircleButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  const _TopCircleButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surface,
        shape: CircleBorder(side: BorderSide(color: colors.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, size: 20, color: colors.text),
          ),
        ),
      ),
    );
  }
}

class _HomePane extends StatefulWidget {
  final bool visible;
  final ValueChanged<String> onOpenSession;
  final VoidCallback onOpenQuickPrompt;
  const _HomePane({super.key, required this.visible, required this.onOpenSession, required this.onOpenQuickPrompt});

  @override
  State<_HomePane> createState() => _HomePaneState();
}

class _HomePaneState extends State<_HomePane> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    // A few pulse cycles, then the orb rests so the screen settles.
    _playPulse(3);
  }

  Future<void> _playPulse(int cycles) async {
    for (var i = 0; i < cycles && mounted; i++) {
      await _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 5) return 'Up late';
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final scope = _ShellScope.maybeOf(context);
    final narrow = MediaQuery.sizeOf(context).width < 900;
    final ready = c.phase == ConnectionPhase.ready;
    final statusColor = ready ? colors.success : colors.warning;
    final sessions = c.recentSessions;

    Widget reveal(int index, Widget child) => _Reveal(delayMs: 60 * index, child: child);

    return Material(
      color: colors.background,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
            child: Row(
              children: [
                if (scope != null && narrow && widget.visible)
                  IconButton(tooltip: 'Sessions', icon: const Icon(Icons.menu_rounded), onPressed: scope.openSessions),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('HARVIS', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.8, color: colors.text)),
                ),
                IconButton(
                  tooltip: 'Notifications',
                  icon: const Icon(Icons.notifications_none_rounded),
                  onPressed: () => showNotificationsSheet(context),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: c.refreshAll,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                children: [
                  reveal(0, Column(
                    children: [
                      SizedBox(
                        height: 128,
                        child: AnimatedBuilder(
                          animation: _pulse,
                          builder: (context, _) => CustomPaint(
                            painter: _OrbPainter(
                              t: _pulse.value,
                              color: statusColor,
                              ring: colors.border,
                            ),
                            child: Center(child: HarvMark(size: 52)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(_greeting, textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: colors.text)),
                      const SizedBox(height: 2),
                      Text('HARVIS on your desktop, in your pocket.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: colors.textMuted)),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(width: 7, height: 7, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${c.serverInfo?.hostname ?? c.profile?.name ?? 'Desktop'} · ${ready ? 'online' : 'connecting'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(context, size: 11.5, color: colors.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )),
                  const SizedBox(height: 18),
                  reveal(2, FilledButton(
                    onPressed: ready ? () => showNewSessionSheet(context) : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                    ),
                    child: const Text('+ New session', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  )),
                  const SizedBox(height: 22),
                  reveal(3, const SectionTitle('Continue where you left off')),
                  if (sessions.isEmpty)
                    reveal(4, Panel(
                      radius: 16,
                      child: Text('No sessions in ${c.workspace}. Create one to get started.', style: TextStyle(fontSize: 13, color: colors.textMuted)),
                    ))
                  else
                    for (var i = 0; i < sessions.take(4).length; i++)
                      reveal(4 + i, Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Panel(
                          radius: 16,
                          onTap: () => widget.onOpenSession(sessions[i].id),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(sessions[i].displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.text)),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${sessions[i].agent ?? 'build'}, ${sessions[i].model?.id ?? 'default'} · ${formatRelative(sessions[i].time.updated > 0 ? sessions[i].time.updated : sessions[i].time.created)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: monoStyle(context, size: 11, color: colors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, color: colors.textMuted),
                            ],
                          ),
                        ),
                      )),
                  reveal(8, Row(
                    children: [
                      Expanded(child: _StatTile(label: 'Sessions', value: c.sessions.length, icon: Icons.forum_outlined, color: colors.primary)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatTile(
                          label: 'MCP',
                          value: c.mcpConnectedCount,
                          icon: Icons.hub_outlined,
                          color: colors.success,
                          onTap: () => scope?.selectTab(3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatTile(
                          label: 'Models',
                          value: c.models.length,
                          icon: Icons.memory_rounded,
                          color: colors.secondary,
                          onTap: () => showModelSheet(context),
                        ),
                      ),
                    ],
                  )),
                  const SizedBox(height: 12),
                  reveal(9, const SectionTitle('Workspace')),
                  reveal(9, Panel(
                    radius: 16,
                    child: Row(
                      children: [
                        Icon(Icons.folder_outlined, size: 18, color: colors.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Text(c.workspace, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12))),
                        OutlinedButton(
                          onPressed: () => showChangeWorkspaceSheet(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          ),
                          child: const Text('Change', style: TextStyle(fontSize: 12.5)),
                        ),
                      ],
                    ),
                  )),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: ready ? widget.onOpenQuickPrompt : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: colors.borderStrong),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('Quick prompt…', style: TextStyle(fontSize: 14.5, color: colors.textMuted))),
                    Icon(Icons.bolt_rounded, size: 20, color: colors.primary),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fades and slides a child in once, after [delayMs].
class _Reveal extends StatefulWidget {
  final int delayMs;
  final Widget child;
  const _Reveal({required this.delayMs, required this.child});

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _curve = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(offset: Offset(0, (1 - _curve.value) * 14), child: child),
      ),
    );
  }
}

/// Count-up stat tile for the home pane.
class _StatTile extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const _StatTile({required this.label, required this.value, required this.icon, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Panel(
      radius: 16,
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 8),
          TweenAnimationBuilder<int>(
            tween: IntTween(begin: 0, end: value),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => Text('$v', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: colors.text)),
          ),
          Text(label, style: TextStyle(fontSize: 11.5, color: colors.textMuted)),
        ],
      ),
    );
  }
}

/// Pulsing concentric rings around the logo; color follows connection status.
class _OrbPainter extends CustomPainter {
  final double t;
  final Color color;
  final Color ring;
  _OrbPainter({required this.t, required this.color, required this.ring});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ring.withValues(alpha: 0.5);
    canvas.drawCircle(center, maxR * 0.5, base);
    canvas.drawCircle(center, maxR * 0.78, base);
    for (var i = 0; i < 2; i++) {
      final phase = (t + i / 2) % 1.0;
      final r = maxR * (0.45 + 0.55 * phase);
      final a = (1 - phase) * 0.35;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = color.withValues(alpha: a),
      );
    }
    canvas.drawCircle(center, 3.5, Paint()..color = color.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) => old.t != t || old.color != color || old.ring != ring;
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
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.32),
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
              for (final f in forms) Padding(padding: const EdgeInsets.only(bottom: 2), child: FormCard(key: ValueKey(f.id), form: f)),
              for (final p in perms) Padding(padding: const EdgeInsets.only(bottom: 2), child: PermissionCard(key: ValueKey(p.id), request: p)),
              for (final r in resolved.take(2))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(LucideIcons.check, size: 15, color: colors.success),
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

class _ComposerState extends State<_Composer> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  // Rebuild when the keyboard opens or closes.
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  final RecorderService _recorder = RecorderService();
  final VoicePlayerService _player = VoicePlayerService();
  List<PromptFile> _attachments = [];
  String _delivery = 'steer';
  bool _recording = false;
  bool _listening = false;
  String _sttPrefix = '';
  bool _showBuiltinKb = false;
  bool _focused = false;
  int _recSeconds = 0;
  final List<double> _levels = [];
  Timer? _recTimer;
  Timer? _mentionDebounce;
  StreamSubscription<double>? _levelSub;
  StreamSubscription<bool>? _playSub;
  List<FsEntry> _mentions = [];
  bool _searchingMentions = false;
  bool _sending = false;
  String? _playingPath;

  HarvController? _controller;
  _ShellScope? _shell;
  bool _loaded = false;

  void _onKbDismiss() {
    if (_showBuiltinKb && mounted) _setBuiltinKb(false);
  }

  void setDraftText(String text) {
    _text.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    _focus.requestFocus();
    if (_controller?.settings.useBuiltinKeyboard ?? false) {
      _setBuiltinKb(true);
    }
  }

  void _setBuiltinKb(bool open) {
    if (_showBuiltinKb == open) return;
    setState(() => _showBuiltinKb = open);
    _shell?.setBuiltinKeyboardOpen(open);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = AppScope.read(context);
    final nextShell = _ShellScope.maybeOf(context);
    if (nextShell?.keyboardDismiss != _shell?.keyboardDismiss) {
      _shell?.keyboardDismiss.removeListener(_onKbDismiss);
      nextShell?.keyboardDismiss.addListener(_onKbDismiss);
    }
    _shell = nextShell;
    if (!_loaded) {
      _loaded = true;
      _text.text = _controller!.settings.draftFor(widget.sessionId);
      _delivery = _controller!.settings.defaultDelivery;
      _text.addListener(_onTextChanged);
      _focus.addListener(_onFocusChanged);
      _playSub = _player.playingStream.listen((_) {
        if (mounted) setState(() => _playingPath = _player.playingPath);
      });
    }
  }

  @override
  void didUpdateWidget(covariant _Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId && _controller != null) {
      _controller!.settings.setDraft(oldWidget.sessionId, _text.text);
      _text.text = _controller!.settings.draftFor(widget.sessionId);
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
      _attachments = [];
      _mentions = [];
    }
  }

  void _onFocusChanged() {
    if (mounted && _focused != _focus.hasFocus) {
      setState(() => _focused = _focus.hasFocus);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shell?.keyboardDismiss.removeListener(_onKbDismiss);
    final shellRef = _shell;
    WidgetsBinding.instance.addPostFrameCallback((_) => shellRef?.setBuiltinKeyboardOpen(false));
    _text.removeListener(_onTextChanged);
    _focus.removeListener(_onFocusChanged);
    _controller?.settings.setDraft(widget.sessionId, _text.text);
    if (_listening) _controller?.services.cancelListening();
    _text.dispose();
    _focus.dispose();
    _recTimer?.cancel();
    _levelSub?.cancel();
    _playSub?.cancel();
    _mentionDebounce?.cancel();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final c = AppScope.read(context);
    c.settings.setDraft(widget.sessionId, _text.text);
    _mentionDebounce?.cancel();
    final m = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(_text.text);
    if (m == null) {
      // Settings no longer notify on every draft keystroke, so rebuild the
      // composer here to refresh the send button state.
      setState(() {
        _mentions = [];
        _searchingMentions = false;
      });
      return;
    }
    setState(() {});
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
      if (!mounted || !_text.text.endsWith('@$q')) return;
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
      try {
        await c.sendCommand(name, args);
      } catch (e) { if (mounted) { _text.text = raw; ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Send failed: $e'), behavior: SnackBarBehavior.floating)); } } } else {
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
      try {
        await c.sendPrompt(body, files: files, sessionId: widget.sessionId, deliveryOverride: delivery); } catch (e) { if (mounted) { _text.text = raw; setState(() => _attachments = files); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Send failed: $e'), behavior: SnackBarBehavior.floating)); } }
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
      if (!mounted) return;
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

  Future<void> _toggleLiveStt() async {
    final c = AppScope.read(context);
    if (_listening) {
      await c.services.stopListening();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final ok = await c.services.requestMic();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Microphone permission is required'), behavior: SnackBarBehavior.floating));
      return;
    }
    final base = _text.text.trimRight();
    _sttPrefix = base.isEmpty ? '' : '$base ';
    setState(() => _listening = true);
    final started = await c.services.startListening(
      onResult: (words, isFinal) {
        if (!mounted) return;
        final combined = '$_sttPrefix$words';
        _text.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
        if (isFinal) {
          setState(() => _listening = false);
        }
      },
      onStatus: (status) {
        if (mounted && (status == 'done' || status == 'notListening')) {
          setState(() => _listening = false);
        }
      },
      onError: (msg) {
        if (!mounted) return;
        setState(() => _listening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Speech engine unavailable ($msg). Tap + or long-press Mic for voice note.'), behavior: SnackBarBehavior.floating),
        );
      },
    );
    if (!started && mounted) {
      setState(() => _listening = false);
      await _toggleRecord();
    }
  }

  Future<void> _transcribeAudioAttachment(PromptFile f, int index, String localPath) async {
    final c = AppScope.read(context);
    if (c.companion != null && File(localPath).existsSync()) {
      try {
        final bytes = await File(localPath).readAsBytes();
        final ext = localPath.split('.').last;
        final txt = await c.companion!.transcribeAudio(bytes, ext: ext);
        if (txt.trim().isNotEmpty && mounted) {
          final base = _text.text.trimRight();
          final next = base.isEmpty ? txt.trim() : '$base ${txt.trim()}';
          _text.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length));
          setState(() => _attachments.remove(f));
          return;
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _attachments.remove(f));
    await c.sendPrompt('Transcribe this voice note and answer it.', files: [f], sessionId: widget.sessionId);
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

  final GlobalKey _plusKey = GlobalKey();
  int _plusPops = 0;

  Future<void> _attachMenu() async {
    final colors = context.colors;
    setState(() => _plusPops++);
    final box = _plusKey.currentContext!.findRenderObject() as RenderBox;
    final top = box.localToGlobal(Offset.zero).dy;
    final screen = MediaQuery.sizeOf(context).height;
    Widget item(BuildContext ctx, IconData icon, String label, VoidCallback run) => InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            Navigator.pop(ctx);
            run();
          },
          child: SizedBox(
            height: 44,
            child: Row(children: [
              const SizedBox(width: 10),
              Icon(icon, size: 18, color: colors.text),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: TextStyle(fontSize: 15, color: colors.text))),
            ]),
          ),
        );
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close menu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 160),
      transitionBuilder: (_, a, __, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(alignment: Alignment.bottomLeft, scale: Tween(begin: 0.95, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
      ),
      pageBuilder: (ctx, _, __) => Stack(children: [
        Positioned(
          left: 12,
          bottom: screen - top + 6,
          width: 240,
          child: Material(
            color: colors.surface,
            elevation: 12,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: colors.border)),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: top - 60),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(6),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  item(ctx, LucideIcons.upload, 'Upload files', _pickFile),
                  item(ctx, LucideIcons.image, 'Choose from gallery', () => _pickImage(ImageSource.gallery)),
                  item(ctx, LucideIcons.camera, 'Take photo', () => _pickImage(ImageSource.camera)),
                  item(ctx, LucideIcons.audioLines, 'Record voice note', _toggleRecord),
                  item(ctx, LucideIcons.clipboardPaste, 'Paste clipboard', () async {
                    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
                    if (t.isNotEmpty && mounted) setDraftText('${_text.text}$t');
                  }),
                  Divider(height: 9, color: colors.border),
                  item(ctx, LucideIcons.squareSlash, 'Slash commands', _showSlashSheet),
                  item(ctx, LucideIcons.atSign, 'Mention a file', () {
                    setDraftText('${_text.text}@');
                    _onTextChanged();
                  }),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Future<void> _showSlashSheet() async {
    final c = AppScope.read(context);
    final box = _plusKey.currentContext!.findRenderObject() as RenderBox;
    final bottom = MediaQuery.sizeOf(context).height - box.localToGlobal(Offset.zero).dy + 6;
    Widget cmd(BuildContext ctx, String name, String desc) => HarvMenuItem(
          label: name,
          note: desc.isEmpty ? null : desc,
          onTap: () {
            Navigator.pop(ctx);
            setDraftText('$name ');
          },
        );
    await showHarvMenu(context, left: 12, bottom: bottom, width: 300, origin: Alignment.bottomLeft, builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          cmd(ctx, '/btw', 'Add a side note while the agent is running'),
          if (c.commands.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No server commands available.')),
          for (final x in c.commands) cmd(ctx, '/${x.name}', x.description),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final offline = c.phase != ConnectionPhase.ready;
    final running = c.isRunning(widget.sessionId);
    final status = c.sendStatus[widget.sessionId];
    final pendingCount = c.settings.offlineOutbox[widget.sessionId]?.length ?? 0;
    final canSend = !_sending && (_text.text.trim().isNotEmpty || _attachments.isNotEmpty);
    final builtinKb = c.settings.useBuiltinKeyboard;
    final modelObj = c.currentModel;
    final modelLabel = modelObj == null
        ? 'model'
        : '${modelObj.id}${modelObj.variant != null && modelObj.variant != 'default' ? ' · ${modelObj.variant}' : ''}';

    return Container(
      color: colors.background,
      child: SafeArea(
        top: false,
        bottom: !_showBuiltinKb,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_mentions.isNotEmpty || _searchingMentions)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      constraints: const BoxConstraints(maxHeight: 170),
                      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: colors.border)),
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
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(
                                      children: [
                                        Icon(e.isDir ? LucideIcons.folder : LucideIcons.fileText, size: 15, color: colors.textMuted),
                                        const SizedBox(width: 8),
                                        Expanded(child: Text(e.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12))),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  if (_listening)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, left: 6, right: 6),
                      child: Row(
                        children: [
                          Icon(LucideIcons.audioLines, color: colors.textMuted, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Listening… speak now (tap mic to stop)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(context, size: 11.5, color: colors.primary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_recording)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Icon(LucideIcons.circleDot, color: colors.danger, size: 14),
                          const SizedBox(width: 6),
                          Text('Recording ${_recSeconds ~/ 60}:${(_recSeconds % 60).toString().padLeft(2, '0')}', style: monoStyle(context, size: 11.5, color: colors.textMuted)),
                          const SizedBox(width: 8), Expanded(child: SizedBox(height: 20, child: ClipRect(child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [for (final v in _levels) Container(width: 2, height: 3 + 17 * v.clamp(0.0, 1.0).toDouble(), margin: const EdgeInsets.only(left: 1), color: colors.secondary)])))), TextButton(onPressed: _cancelRecord, child: const Text('Cancel', style: TextStyle(fontSize: 12))),
                        ],
                      ),
                    ),
                  if (status != null && status != 'delivered')
                    Padding(
                      padding: const EdgeInsets.only(left: 6, bottom: 4),
                      child: Text(status == 'queued' ? 'Queued ($pendingCount)' : status, style: TextStyle(fontSize: 12, color: status == 'failed' ? colors.danger : colors.warning)),
                    ),
                  Container(
                    decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: colors.border)),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_attachments.isNotEmpty)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(6, 8, 6, 2),
                          child: Row(children: [for (var i = 0; i < _attachments.length; i++) _attachmentChip(context, _attachments[i], i)]),
                        ),
                      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        IconButton(
                          key: _plusKey,
                          tooltip: 'Attach & commands',
                          onPressed: _recording ? null : _attachMenu,
                          icon: _pop('plus$_plusPops', HarvIcon('plus', size: 20, color: colors.text)),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _text,
                            focusNode: _focus,
                            readOnly: _recording || builtinKb,
                            showCursor: true,
                            minLines: 1,
                            maxLines: 5,
                            onTap: builtinKb ? () => _setBuiltinKb(true) : null,
                            textCapitalization: TextCapitalization.sentences,
                            style: const TextStyle(fontSize: 15),
                            decoration: InputDecoration(
                              hintText: offline ? 'Offline, will queue…' : 'Write a message…',
                              filled: false,
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            onSubmitted: (_) {
                              if (_delivery == 'steer' || !running) _send();
                            },
                          ),
                        ),
                        if (running && canSend)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Semantics(
                              button: true,
                              label: 'Send mode: $_delivery. Tap to switch',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _delivery = _delivery == 'steer' ? 'queue' : 'steer'),
                                child: Container(
                                  height: 32,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: BorderRadius.circular(8)),
                                  child: Row(children: [
                                    Text(_delivery == 'steer' ? 'Steer' : 'Queue', style: const TextStyle(fontSize: 13)),
                                    const SizedBox(width: 4),
                                    const Icon(LucideIcons.arrowUpDown, size: 13),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                        GestureDetector(
                          onLongPress: _toggleRecord,
                          child: IconButton(
                            onPressed: _recording ? _toggleRecord : _toggleLiveStt,
                            icon: HarvIcon((_listening || _recording) ? 'stop' : 'mic', size: 18, color: (_listening || _recording) ? colors.danger : colors.text),
                          ),
                        ),
                        if (running)
                          IconButton(
                            tooltip: 'Stop turn',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            padding: EdgeInsets.zero,
                            onPressed: () => c.interruptActive(),
                            icon: _pop('stop', HarvIcon('stop', size: 18, color: colors.danger)),
                          ),
                        if (canSend)
                          IconButton(
                            tooltip: _delivery == 'queue' && running ? 'Queue message' : 'Send',
                            onPressed: _send,
                            icon: HarvIcon(_sending ? 'wait' : 'send', size: 20, color: colors.text),
                          )
                        else if (!running)
                          IconButton(
                            tooltip: 'Send',
                            onPressed: () => _focus.requestFocus(),
                            icon: HarvIcon('send', size: 20, color: colors.textMuted),
                          ),
                      ]),
                    ]),
                  ),
                  // Hidden while the keyboard is up, so the keyboard covers everything below the input.
                  if (View.of(context).viewInsets.bottom == 0 && !_showBuiltinKb)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            'HARVIS can make mistakes. Check important changes.',
                            maxLines: 2,
                            style: TextStyle(fontSize: 12, color: colors.textMuted),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _modeSwitch(context, c),
                        const SizedBox(width: 6),
                        _selChip(context, modelLabel, () => showModelSheet(context)),
                      ]),
                    ),
                ],
              ),
            ),
            if (builtinKb && _showBuiltinKb)
              BuiltinKeyboard(
                controller: _text,
                onHide: () => _setBuiltinKb(false),
                onEnter: _send,
              ),
          ],
        ),
      ),
    );
  }

  Widget _pop(String key, Widget child) => TweenAnimationBuilder<double>(
        key: ValueKey(key),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 700),
        builder: (_, t, c) => Transform.scale(scale: 1 + 0.25 * math.sin(math.pi * t) * (1 - t), child: c),
        child: child,
      );

  Widget _modeSwitch(BuildContext context, HarvController c) {
    final colors = context.colors;
    final primary = c.agents.where((a) => !a.hidden && a.mode != 'subagent').toList();
    final onlyPlanBuild = primary.length == 2 && primary.every((a) => a.id == 'plan' || a.id == 'build');
    if (!onlyPlanBuild) return _selChip(context, c.currentAgent, () => showAgentSheet(context));
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final id in const ['plan', 'build'])
          Semantics(
            selected: c.currentAgent == id,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => c.setActiveAgent(id),
              child: Container(
                height: 32,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(color: c.currentAgent == id ? colors.surfaceHigh : Colors.transparent, borderRadius: BorderRadius.circular(6)),
                child: Text(id == 'plan' ? 'Plan' : 'Build', style: TextStyle(fontSize: 12, color: c.currentAgent == id ? colors.text : colors.textMuted)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _selChip(BuildContext context, String label, VoidCallback onTap) {
    final colors = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        height: 36,
        constraints: const BoxConstraints(maxWidth: 110),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(8)),
        child: Center(widthFactor: 1, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.text))),
      ),
    );
  }

  Widget _attachmentChip(BuildContext context, PromptFile f, int index) {
    final colors = context.colors;
    final isImage = f.isImage && f.uri.startsWith('data:');
    final isAudio = f.isAudio || f.uri.endsWith('.m4a');
    final localPath = f.uri.startsWith('file://') ? Uri.parse(f.uri).toFilePath() : null;
    final playable = isAudio && localPath != null;
    final name = Text(f.name ?? 'attachment', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: colors.textMuted));
    Widget body;
    if (isImage) {
      body = GestureDetector(
        onTap: () {
          final bytes = decodeDataUrlCached(f.uri);
          if (bytes != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => InteractiveImageViewer(bytes: bytes, title: f.name ?? 'Image')));
        },
        child: SizedBox.expand(child: PinchableImage(dataUrl: f.uri)),
      );
    } else if (playable) {
      body = Column(children: [
        Expanded(
          child: IconButton(
            tooltip: _playingPath == localPath ? 'Stop playback' : 'Play voice note',
            onPressed: () => _player.toggle(localPath),
            icon: Icon(_playingPath == localPath ? LucideIcons.square : LucideIcons.play, size: 18, color: colors.text),
          ),
        ),
        if (File(localPath).existsSync())
          InkWell(
            onTap: () => _transcribeAudioAttachment(f, index, localPath),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('Transcribe', style: TextStyle(fontSize: 11, color: colors.text))),
          ),
      ]);
    } else {
      body = Padding(
        padding: const EdgeInsets.all(4),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(isAudio ? LucideIcons.audioLines : LucideIcons.fileText, size: 18, color: colors.textMuted), const SizedBox(height: 4), name]),
      );
    }
    return Container(
      width: 72,
      height: 72,
      margin: const EdgeInsets.only(right: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: BorderRadius.circular(12)),
      foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: colors.border)),
      child: Stack(fit: StackFit.expand, children: [
        body,
        Positioned(
          top: 0,
          right: 0,
          child: Semantics(
            button: true,
            label: 'Remove attachment',
            child: GestureDetector(
              onTap: () => setState(() => _attachments.removeAt(index)),
              child: Container(
                width: 26,
                height: 26,
                decoration: const BoxDecoration(color: Color(0xBB000000), borderRadius: BorderRadius.only(bottomLeft: Radius.circular(10))),
                child: const Icon(LucideIcons.x, size: 14, color: Colors.white),
              ),
            ),
          ),
        ),
      ]),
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
  if (!context.mounted) return;
  await showAppSheet<void>(
    context,
    builder: (_) => _NewSessionSheet(controller: c),
  );
}

class _NewSessionSheet extends StatefulWidget {
  final HarvController controller;
  const _NewSessionSheet({required this.controller});
  @override
  State<_NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends State<_NewSessionSheet> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _promptCtrl = TextEditingController();
  late String _agent;
  bool _sendFirst = true;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _agent = c.activeSession?.agent ?? (c.agents.isNotEmpty ? c.agents.firstWhere((a) => a.id == 'build', orElse: () => c.agents.first).id : 'build');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHeader('New session', subtitle: 'Runs on the desktop in the current workspace'),
          TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: 'Title (optional)', hintText: 'What are we working on?', prefixIcon: Icon(Icons.title_rounded))),
          const SizedBox(height: 10),
          Text('AGENT', style: TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: colors.textFaint)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in c.agents.where((a) => a.mode != 'subagent' && !a.hidden))
                ChoiceChip(label: Text(a.name.isEmpty ? a.id : a.name), selected: _agent == a.id, onSelected: (_) => setState(() => _agent = a.id)),
            ],
          ),
          if (c.agents.where((a) => a.id == _agent).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(c.agents.firstWhere((a) => a.id == _agent).description, style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.35))),
          const SizedBox(height: 10),
          TextField(controller: _promptCtrl, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'First prompt (optional)', hintText: 'Ask HARVIS to do something…', prefixIcon: Icon(Icons.chat_bubble_outline_rounded))),
          const SizedBox(height: 6),
          SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Send the prompt immediately', style: TextStyle(fontSize: 13.5)), value: _sendFirst, onChanged: (v) => setState(() => _sendFirst = v)),
          const SizedBox(height: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () async {
              final title = _titleCtrl.text.trim();
              final prompt = _promptCtrl.text.trim();
              final agent = _agent;
              Navigator.pop(context);
              final s = await c.newSession(title: title.isEmpty ? null : title, agent: agent);
              if (s != null && prompt.isNotEmpty && _sendFirst) {
                await c.sendPrompt(prompt, sessionId: s.id, agent: agent);
              }
            },
            icon: const Icon(Icons.add_comment_outlined, size: 18),
            label: const Text('Create session'),
          ),
        ],
      ),
    );
  }
}

Future<void> showQuickPromptSheet(BuildContext context) async {
  final c = AppScope.read(context);
  await showAppSheet<void>(
    context,
    builder: (_) => _QuickPromptSheet(controller: c),
  );
}

class _QuickPromptSheet extends StatefulWidget {
  final HarvController controller;
  const _QuickPromptSheet({required this.controller});
  @override
  State<_QuickPromptSheet> createState() => _QuickPromptSheetState();
}

class _QuickPromptSheetState extends State<_QuickPromptSheet> {
  final TextEditingController _promptCtrl = TextEditingController();

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader('Quick prompt', subtitle: 'Starts a new session and sends the prompt'),
          TextField(controller: _promptCtrl, autofocus: true, minLines: 2, maxLines: 6, decoration: const InputDecoration(hintText: 'Ask HARVIS…')),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () async {
              final text = _promptCtrl.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(context);
              final s = await c.newSession();
              if (s != null) await c.sendPrompt(text, sessionId: s.id);
            },
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text('Send', style: TextStyle(color: colors.onPrimary)),
          ),
        ],
      ),
    );
  }
}

Future<void> showSessionOptions(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final s = c.activeSession;
  if (s == null) return;
  final top = MediaQuery.paddingOf(context).top + 52;
  await showHarvMenu(context, right: 8, top: top, width: 290, origin: Alignment.topRight, builder: (ctx) {
    void run(VoidCallback f) {
      Navigator.pop(ctx);
      f();
    }

    Widget tile(IconData icon, String label, VoidCallback f) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => run(f),
            child: Container(
              height: 58,
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: colors.surfaceHigh, borderRadius: BorderRadius.circular(10)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 18, color: colors.text), const SizedBox(height: 4), Text(label, style: TextStyle(fontSize: 11, color: colors.text))]),
            ),
          ),
        );
    Widget item(IconData icon, String label, VoidCallback? f, {Color? color}) => HarvMenuItem(icon: icon, label: label, color: color, onTap: f == null ? null : () => run(f));
    final usage = c.contextUsage;
    final pinned = c.settings.isPinned(s.id);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.displayTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.text)),
          Text(s.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: colors.textMuted)),
        ]),
      ),
      Row(children: [
        tile(LucideIcons.pencil, 'Rename', () async {
          final name = await promptTextDialog(context, title: 'Rename session', initialValue: s.title, hintText: 'Session title');
          if (name != null && name.trim().isNotEmpty) await c.renameSession(s.id, name);
        }),
        tile(pinned ? LucideIcons.pinOff : LucideIcons.pin, pinned ? 'Unpin' : 'Pin', () => c.togglePin(s.id)),
        tile(LucideIcons.download, 'Export', () => showHarvMenu(context, right: 8, top: top, width: 220, origin: Alignment.topRight, builder: (x) {
              Widget export(IconData i, String l, Future<String> Function() get, String subject) => HarvMenuItem(icon: i, label: l, onTap: () async {
                    Navigator.pop(x);
                    final out = await get();
                    if (out.isNotEmpty) await c.services.shareText(out, subject: subject);
                  });
              return Column(mainAxisSize: MainAxisSize.min, children: [
                export(LucideIcons.fileText, 'Export markdown', () => c.exportMarkdown(s.id), s.displayTitle),
                export(LucideIcons.braces, 'Export JSON', () => c.exportJson(s.id), '${s.displayTitle}.json'),
              ]);
            })),
        tile(s.archived ? LucideIcons.archiveRestore : LucideIcons.archive, s.archived ? 'Unarchive' : 'Archive', () => c.archiveSession(s.id, archived: !s.archived)),
      ]),
      if (usage != null && usage.hasData)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Context', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              Text('${(usage.used / 1000).round()}k / ${(usage.limit / 1000).round()}k', style: TextStyle(fontSize: 12, color: colors.textMuted)),
            ]),
            const SizedBox(height: 6),
            LinearProgressIndicator(minHeight: 4, borderRadius: BorderRadius.circular(2), value: (usage.used / usage.limit).clamp(0.0, 1.0).toDouble(), backgroundColor: colors.border, color: colors.secondary),
          ]),
        ),
      item(LucideIcons.fileDiff, 'Session changes', () async {
        await c.fetchSessionDiff();
        if (context.mounted) showSessionDiffSheet(context);
      }),
      item(LucideIcons.terminal, 'Agent terminal', () => c.openAgentTerminal(s.id)),
      item(LucideIcons.listChecks, 'Plan files', () => showPlansSheet(context)),
      HarvMenuItem(icon: LucideIcons.cpu, label: 'Model & variant', note: s.model?.ref ?? 'default', onTap: () => run(() => showModelSheet(context))),
      HarvMenuItem(icon: LucideIcons.bot, label: 'Agent', note: s.agent ?? 'build', onTap: () => run(() => showAgentSheet(context))),
      Divider(height: 9, color: colors.border),
      item(LucideIcons.minimize2, 'Compact context', () => c.compactActive()),
      item(LucideIcons.gitFork, 'Fork session', () => c.forkActive()),
      HarvMenuItem(icon: LucideIcons.redo2, label: 'Redo last undo', note: c.canRedo ? null : 'Nothing to redo', onTap: c.canRedo ? () => run(() => c.redo()) : null),
      item(LucideIcons.gitBranch, 'Worktrees', () => showWorktreesSheet(context)),
      item(LucideIcons.shieldCheck, 'Saved permissions', () => showSavedPermissionsSheet(context)),
      item(LucideIcons.copy, 'Copy session id', () => copyWithToast(context, s.id, label: 'Session id copied')),
      Divider(height: 9, color: colors.border),
      item(LucideIcons.trash2, 'Delete session', () async {
        final ok = await confirmDialog(context, title: 'Delete session?', message: 'This removes "${s.displayTitle}" and its messages from the desktop. It cannot be undone.', confirm: 'Delete', destructive: true);
        if (ok == true) await c.deleteSession(s.id);
      }, color: colors.danger),
    ]);
  });
}

Future<void> showSessionActionSheet(BuildContext context, SessionInfo session) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final pinned = c.settings.isPinned(session.id);
  final box = context.findRenderObject() as RenderBox;
  final at = box.localToGlobal(box.size.centerRight(Offset.zero));
  // The row can be rebuilt while the menu is open, so dialogs use the navigator's context.
  final host = Navigator.of(context).context;
  await showHarvMenuAt(context, at, builder: (ctx) {
    Widget item(IconData icon, String label, VoidCallback f, {Color? color}) => HarvMenuItem(icon: icon, label: label, color: color, onTap: () {
          Navigator.pop(ctx);
          f();
        });
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      item(LucideIcons.pencil, 'Rename', () async {
        final name = await promptTextDialog(host, title: 'Rename session', initialValue: session.title, hintText: 'Session title');
        if (name != null && name.trim().isNotEmpty) await c.renameSession(session.id, name);
      }),
      item(pinned ? LucideIcons.pinOff : LucideIcons.pin, pinned ? 'Unpin' : 'Pin to top', () => c.togglePin(session.id)),
      item(session.archived ? LucideIcons.archiveRestore : LucideIcons.archive, session.archived ? 'Unarchive' : 'Archive', () => c.archiveSession(session.id, archived: !session.archived)),
      item(LucideIcons.gitFork, 'Fork session', () {
        if (c.activeSessionId != session.id) {
          c.openSession(session.id).then((_) => c.forkActive());
        } else {
          c.forkActive();
        }
      }),
      item(LucideIcons.copy, 'Copy session id', () => copyWithToast(host, session.id, label: 'Session id copied')),
      Divider(height: 9, color: colors.border),
      item(LucideIcons.trash2, 'Delete session', () async {
        final ok = await confirmDialog(host, title: 'Delete session?', message: 'This removes "${session.displayTitle}" and its messages from the desktop. It cannot be undone.', confirm: 'Delete', destructive: true);
        if (ok == true) await c.deleteSession(session.id);
      }, color: colors.danger),
    ]);
  });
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
                      IconButton(
                        tooltip: 'Delete',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final ok = await confirmDialog(context, title: 'Delete session?', message: 'This removes "${s.displayTitle}" and cannot be undone.', confirm: 'Delete', destructive: true);
                          if (ok == true) await c.deleteSession(s.id);
                        },
                      ),
                    ],
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    c.showChat(s.id);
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
  final current = c.currentAgent;
  await showHarvMenu(context, right: 12, bottom: MediaQuery.paddingOf(context).bottom + 56, width: 300, origin: Alignment.bottomRight, builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (c.agents.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No agents reported by the desktop server.')),
        for (final a in c.agents)
          HarvMenuItem(
            icon: a.mode == 'subagent' ? LucideIcons.network : LucideIcons.bot,
            label: a.name.isEmpty ? a.id : a.name,
            note: a.description.isEmpty ? null : a.description,
            selected: a.id == current,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Pill(label: a.mode, color: a.mode == 'subagent' ? colors.secondary : colors.primary),
              if (a.id == current) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(LucideIcons.check, size: 16, color: colors.secondary)),
            ]),
            onTap: () async {
              Navigator.pop(ctx);
              if (a.mode == 'subagent') {
                copyWithToast(context, '@${a.id} ', label: 'Copied @${a.id} — paste in prompt to invoke subagent');
                return;
              }
              await c.setActiveAgent(a.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Agent switched to ${a.name.isEmpty ? a.id : a.name}'), duration: const Duration(milliseconds: 1200), behavior: SnackBarBehavior.floating));
              }
            },
          ),
      ]));
}

Future<void> showModelSheet(BuildContext context) async {
  final c = AppScope.read(context);
  await showHarvMenu(context, right: 12, bottom: MediaQuery.paddingOf(context).bottom + 56, width: 320, origin: Alignment.bottomRight, builder: (_) => _ModelSheet(controller: c));
}

class _ModelSheet extends StatefulWidget {
  final HarvController controller;
  const _ModelSheet({required this.controller});
  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  ModelInfo? _selected;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final current = c.currentModel;
    _selected = c.models.where((m) => m.id == current?.id).isNotEmpty
        ? c.models.firstWhere((m) => m.id == current?.id)
        : (c.models.isNotEmpty ? c.models.first : null);
  }

  Future<void> _apply(ModelInfo m, {String? variant}) async {
    await widget.controller.setActiveModel(m.ref(variant: variant));
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Model set to ${m.name.isEmpty ? m.id : m.name}${variant != null && variant != 'default' ? ' ($variant)' : ''}'),
          duration: const Duration(milliseconds: 1200),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    final current = c.currentModel;
    final sel = _selected;
    String title(ModelInfo m) => m.name.isEmpty ? m.id : m.name;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (c.models.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No models reported by the server')),
      for (final m in c.models)
        HarvMenuItem(
          label: title(m),
          note: '${m.providerID}/${m.id}',
          onTap: () => _apply(m, variant: current?.id == m.id ? current?.variant : null),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (m.id == current?.id) Icon(LucideIcons.check, size: 16, color: colors.secondary),
            if (m.variants.isNotEmpty)
              IconButton(tooltip: 'Pick variant', icon: Icon(LucideIcons.slidersHorizontal, size: 16, color: m.id == sel?.id ? colors.text : colors.textMuted), onPressed: () => setState(() => _selected = m)),
          ]),
        ),
      if (sel != null) ...[
        Divider(height: 9, color: colors.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Variant for ${title(sel)}', style: TextStyle(fontSize: 12, color: colors.textMuted)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final v in sel.variants) ChoiceChip(label: Text(v), selected: current?.id == sel.id && (current?.variant ?? 'default') == v, onSelected: (_) => _apply(sel, variant: v)),
            ]),
            const SizedBox(height: 6),
            Text('Context ${sel.contextLimit > 0 ? sel.contextLimit : '—'}, output ${sel.outputLimit > 0 ? sel.outputLimit : '—'}', style: TextStyle(fontSize: 11, color: colors.textMuted)),
          ]),
        ),
      ],
    ]);
  }
}

Future<void> showChangeWorkspaceSheet(BuildContext context) async {
  final c = AppScope.read(context);
  await showAppSheet<void>(
    context,
    builder: (_) => _ChangeWorkspaceSheet(controller: c),
  );
}

class _ChangeWorkspaceSheet extends StatefulWidget {
  final HarvController controller;
  const _ChangeWorkspaceSheet({required this.controller});
  @override
  State<_ChangeWorkspaceSheet> createState() => _ChangeWorkspaceSheetState();
}

class _ChangeWorkspaceSheetState extends State<_ChangeWorkspaceSheet> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.controller.workspace);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    final dirs = <String>{c.workspace, ...c.sessions.map((s) => s.directory).where((d) => d.isNotEmpty), ...c.profiles.map((p) => p.workspace).where((w) => w.isNotEmpty)}.toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader('Workspace', subtitle: 'Directory the agent works in on the desktop'),
          TextField(controller: _ctrl, autofocus: false, decoration: const InputDecoration(labelText: 'Directory path', prefixIcon: Icon(Icons.folder_open_rounded))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in dirs) ActionChip(label: Text(d, style: monoStyle(context, size: 11)), onPressed: () => _ctrl.text = d),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () async {
              final dir = _ctrl.text.trim();
              if (dir.isEmpty) return;
              Navigator.pop(context);
              await c.changeWorkspace(dir);
            },
            icon: const Icon(Icons.check_rounded, size: 18),
            label: Text('Use workspace', style: TextStyle(color: colors.onPrimary)),
          ),
        ],
      ),
    );
  }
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
                    c.showChat(n.sessionId!);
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
  var side = false;
  final c = AppScope.read(context);
  final colors = context.colors;
  await showAppSheet<void>(
    context,
    builder: (ctx) => StatefulBuilder( builder: (ctx, setS) { return Column( mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [ SheetHeader('Session changes', subtitle: '${c.sessionDiffs.length} file${c.sessionDiffs.length == 1 ? '' : 's'} · worktree diff', trailing: IconButton(tooltip: 'Side-by-side', icon: const Icon(Icons.compare_arrows_rounded), onPressed: () => setS(() => side = !side))),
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
  c.refreshWorktrees();
  await showAppSheet<void>(
    context,
    builder: (_) => ListenableBuilder(listenable: c, builder: (_, __) => _WorktreesSheet(controller: c)),
  );
}

class _WorktreesSheet extends StatefulWidget {
  final HarvController controller;
  const _WorktreesSheet({required this.controller});
  @override
  State<_WorktreesSheet> createState() => _WorktreesSheetState();
}

class _WorktreesSheetState extends State<_WorktreesSheet> {
  final TextEditingController _branchCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _branchCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHeader('Worktrees', subtitle: 'Isolated git checkouts on the desktop'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: TextField(controller: _branchCtrl, decoration: const InputDecoration(labelText: 'Branch (optional)', isDense: true, prefixIcon: Icon(Icons.call_split_rounded, size: 18)))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Name (optional)', isDense: true, prefixIcon: Icon(Icons.label_outline_rounded, size: 18)))),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await c.createWorktree(branch: _branchCtrl.text.trim().isEmpty ? null : _branchCtrl.text.trim(), name: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim());
                    _branchCtrl.clear();
                    _nameCtrl.clear();
                    if (mounted) setState(() {});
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
                        subtitle: Text('${w.directory}${w.strategy == null ? '' : ' · ${w.strategy}'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: colors.textMuted)),
                        trailing: IconButton(
                          tooltip: 'Remove worktree',
                          icon: Icon(Icons.delete_outline_rounded, size: 19, color: colors.danger),
                          onPressed: () async {
                            final ok = await confirmDialog(context, title: 'Remove worktree?', message: w.directory, confirm: 'Remove', destructive: true);
                            if (ok == true) {
                              await c.removeWorktree(w.directory, force: true);
                              if (mounted) setState(() {});
                            }
                          },
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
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
  await showAppSheet<void>(
    context,
    builder: (_) => _PlanViewerSheet(controller: c, path: path, body: body),
  );
}

class _PlanViewerSheet extends StatefulWidget {
  final HarvController controller;
  final String path;
  final String body;
  const _PlanViewerSheet({required this.controller, required this.path, required this.body});
  @override
  State<_PlanViewerSheet> createState() => _PlanViewerSheetState();
}

class _PlanViewerSheetState extends State<_PlanViewerSheet> {
  final TextEditingController _reviseCtrl = TextEditingController();

  @override
  void dispose() {
    _reviseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    final sessionId = c.activeSessionId;
    final path = widget.path;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(path.split('/').last, subtitle: path),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Panel(child: MarkdownBlock(widget.body)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(controller: _reviseCtrl, minLines: 1, maxLines: 3, decoration: const InputDecoration(hintText: 'What should change? (for Revise)', isDense: true, prefixIcon: Icon(Icons.edit_outlined, size: 18))),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final msg = _reviseCtrl.text.trim();
                        if (msg.isEmpty) return;
                        Navigator.pop(context);
                        if (sessionId == null) {
                          c.notifyUser('Revise plan', 'Open a session, then send: Revise $path: $msg');
                        } else {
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
                      style: FilledButton.styleFrom(backgroundColor: colors.success, foregroundColor: colors.onPrimary),
                      onPressed: () async {
                        Navigator.pop(context);
                        if (sessionId == null) {
                          c.notifyUser('Approve plan', 'Open a session, then send: Approve $path');
                        } else {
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
                  Navigator.pop(context);
                  c.notifyUser('Plan closed', 'No changes sent for $path');
                },
                child: Text('Cancel', style: TextStyle(color: colors.textMuted)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}