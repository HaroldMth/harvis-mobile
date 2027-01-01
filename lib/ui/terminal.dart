import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../core/theme.dart';
import '../protocol/models.dart';
import '../protocol/transport.dart';
import '../state/controller.dart';
import 'builtin_keyboard.dart';
import 'chat.dart';
import 'widgets.dart';

class _PtyTab {
  final String id;
  String title;
  final Terminal terminal;
  final TerminalController controller = TerminalController();
  TerminalSocket? socket;
  StreamSubscription<String>? sub;
  final List<TerminalHighlight> highlights = [];

  _PtyTab({required this.id, required this.title, required this.terminal});

  void dispose() {
    sub?.cancel();
    socket?.close();
    clearHighlights();
    controller.dispose();
  }

  void clearHighlights() {
    for (final h in highlights) {
      h.dispose();
    }
    highlights.clear();
  }
}

/// Interactive xterm WebSocket PTY + dedicated read-only Agent Output terminals.
/// Supports `fish` as the default shell, pinch & button font zoom, extra keys
/// with sticky CTRL + paste, and direct typing into the terminal view.
class TerminalPage extends StatefulWidget {
  const TerminalPage({super.key});
  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final List<_PtyTab> _tabs = [];
  final Map<String, TerminalController> _agentControllers = {};
  final Map<String, List<TerminalHighlight>> _agentHighlights = {};
  String? _selectedKey; // 'pty:<id>' or 'agent:<sid>'
  bool _loading = true;
  bool _showSearch = false;
  bool _ctrlSticky = false;
  bool _showBuiltinKb = false;
  ValueListenable<int>? _kbDismissSource;
  double _basePinchFont = 12.5;
  final TextEditingController _search = TextEditingController();
  int _matches = 0;
  int _tabCounter = 0;
  HarvController? _controller;

  @override
  void initState() {
    super.initState();
    _loading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = AppScope.read(context);
    final dismiss = ChatShell.keyboardDismissOf(context);
    if (dismiss != _kbDismissSource) {
      _kbDismissSource?.removeListener(_onKbDismiss);
      _kbDismissSource = dismiss;
      _kbDismissSource?.addListener(_onKbDismiss);
    }
    if (_controller != c) {
      _controller?.removeListener(_onController);
      _controller = c;
      _controller!.addListener(_onController);
      if (c.focusAgentTerminalSessionId != null) {
        _selectedKey = 'agent:${c.focusAgentTerminalSessionId!}';
        _loading = false;
      }
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onController);
    _kbDismissSource?.removeListener(_onKbDismiss);
    for (final t in _tabs) {
      t.dispose();
    }
    for (final hl in _agentHighlights.values) {
      for (final h in hl) {
        h.dispose();
      }
    }
    for (final ac in _agentControllers.values) {
      ac.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  void _onController() {
    final c = _controller;
    if (c == null || !mounted) return;
    if (c.pendingPtyCwd != null) {
      final dir = c.pendingPtyCwd!;
      final cmd = c.pendingPtyCommand ?? c.settings.preferredShell;
      c.consumePtyRequest();
      _createTab(command: cmd == 'default' ? null : cmd, cwd: dir, title: dir.split('/').last);
    } else if (c.focusAgentTerminalSessionId != null) {
      final sid = c.focusAgentTerminalSessionId!;
      c.consumePtyRequest();
      setState(() {
        _selectedKey = 'agent:$sid';
        _setBuiltinKb(false);
      });
    }
  }

  void _onKbDismiss() {
    if (_showBuiltinKb && mounted) _setBuiltinKb(false);
  }

  void _setBuiltinKb(bool open) {
    if (_showBuiltinKb == open) return;
    setState(() => _showBuiltinKb = open);
    ChatShell.setBuiltinKeyboardOpen(context, open);
  }

  Future<void> _init() async {
    final c = AppScope.read(context);
    if (c.pendingPtyCwd != null || c.focusAgentTerminalSessionId != null) {
      _onController();
    }
    final t = c.transport;
    if (t == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final existing = await t.listPty(directory: c.workspace);
      for (final p in existing.take(4)) {
        await _attachExisting(p);
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _loading = false);
    if (_tabs.isEmpty && _selectedKey == null) {
      final pref = c.settings.preferredShell;
      await _createTab(command: pref == 'default' ? null : pref);
    } else if (_selectedKey == null && _tabs.isNotEmpty) {
      setState(() => _selectedKey = 'pty:${_tabs.first.id}');
    }
  }

  Future<void> _attachExisting(PtyInfo p) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    final tab = _newTabObject(p.id, p.title.isEmpty ? (p.command.isEmpty ? 'shell' : p.command) : p.title);
    try {
      final sock = await t.connectPty(p.id, rows: 30, cols: 100, directory: c.workspace);
      _wire(tab, sock, t);
      if (mounted) {
        setState(() {
          _tabs.add(tab);
          _selectedKey ??= 'pty:${tab.id}';
        });
      }
    } catch (_) {
      tab.dispose();
    }
  }

  _PtyTab _newTabObject(String id, String title) {
    late final _PtyTab tab;
    final terminal = Terminal(maxLines: 5000);
    tab = _PtyTab(id: id, title: title, terminal: terminal);
    terminal.onOutput = (data) {
      tab.socket?.send(data);
    };
    Timer? resizeTimer;
    terminal.onResize = (w, h, pw, ph) {
      resizeTimer?.cancel();
      resizeTimer = Timer(const Duration(milliseconds: 200), () => tab.socket?.resize(h, w));
    };
    terminal.onTitleChange = (title) {
      if (mounted && title.isNotEmpty) setState(() => tab.title = title);
    };
    return tab;
  }

  void _wire(_PtyTab tab, TerminalSocket sock, OpenCodeTransport t) {
    tab.socket = sock;
    tab.sub = sock.output.listen((data) {
      tab.terminal.write(data);
    }, onError: (_) {}, onDone: () {
      tab.terminal.write('\r\n\x1b[33m[session ended]\x1b[0m\r\n');
    });
    // Match the PTY to the real viewport; onResize keeps it in sync afterwards.
    sock.resize(tab.terminal.viewHeight, tab.terminal.viewWidth);
  }

  Future<void> _createTab({String? command, String? cwd, String? title}) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    setState(() => _loading = true);
    final shellCmd = command ?? (c.settings.preferredShell == 'default' ? null : c.settings.preferredShell);
    final effectiveCwd = cwd ?? c.workspace;
    try {
      _tabCounter++;
      final fallbackTitle = '${shellCmd ?? 'shell'} $_tabCounter';
      final pty = await t.createPty(
        command: shellCmd,
        cwd: effectiveCwd,
        directory: effectiveCwd,
        title: title ?? fallbackTitle,
      );
      final tab = _newTabObject(pty.id, pty.title.isEmpty ? fallbackTitle : pty.title);
      final sock = await t.connectPty(pty.id, rows: 30, cols: 100, directory: effectiveCwd).catchError((Object e) {
        t.deletePty(pty.id, directory: effectiveCwd).catchError((_) {});
        throw e;
      });
      _wire(tab, sock, t);
      if (!mounted) return;
      setState(() {
        _tabs.add(tab);
        _selectedKey = 'pty:${tab.id}';
        _loading = false;
      });
    } catch (e) {
      // Fall back to the server's own shell and folder: the preferred shell may not be
      // installed, or the saved workspace may not exist on this desktop (both give HTTP 500).
      {
        try {
          final pty = await t.createPty(command: null, cwd: null, directory: null, title: title ?? 'shell $_tabCounter');
          final tab = _newTabObject(pty.id, pty.title.isEmpty ? 'shell $_tabCounter' : pty.title);
          final sock = await t.connectPty(pty.id, rows: 30, cols: 100, directory: null);
          _wire(tab, sock, t);
          if (!mounted) return;
          setState(() {
            _tabs.add(tab);
            _selectedKey = 'pty:${tab.id}';
            _loading = false;
          });
          return;
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _loading = false);
      final where = effectiveCwd.isEmpty ? 'desktop default folder' : effectiveCwd;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open terminal (${shellCmd ?? 'default shell'} in $where): $e'), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _closeTab(int index) async {
    final tab = _tabs[index];
    final c = AppScope.read(context);
    final t = c.transport;
    final dir = c.workspace;
    setState(() {
      _tabs.removeAt(index);
      if (_selectedKey == 'pty:${tab.id}') {
        if (_tabs.isNotEmpty) {
          _selectedKey = 'pty:${_tabs.last.id}';
        } else if (c.agentTerminals.isNotEmpty) {
          _selectedKey = 'agent:${c.agentTerminals.first.sessionId}';
        } else {
          _selectedKey = null;
        }
      }
    });
    tab.dispose();
    try {
      if (t != null) await t.deletePty(tab.id, directory: dir);
    } catch (_) {
      // Tabs opened by the fallback live in the server's default location.
      try {
        await t?.deletePty(tab.id, directory: null);
      } catch (_) {}
    }
  }

  void _closeAgentTab(String sid) {
    final c = AppScope.read(context);
    _agentControllers.remove(sid)?.dispose();
    for (final h in _agentHighlights.remove(sid) ?? const <TerminalHighlight>[]) {
      h.dispose();
    }
    c.closeAgentTerminal(sid);
    setState(() {
      if (_selectedKey == 'agent:$sid') {
        if (c.agentTerminals.isNotEmpty) {
          _selectedKey = 'agent:${c.agentTerminals.first.sessionId}';
        } else if (_tabs.isNotEmpty) {
          _selectedKey = 'pty:${_tabs.last.id}';
        } else {
          _selectedKey = null;
        }
      }
    });
  }

  Future<void> _newTabSheet() async {
    final c = AppScope.read(context);
    await showAppSheet<void>(
      context,
      builder: (_) => _NewTabSheet(
        defaultCommand: c.settings.preferredShell,
        onStart: (command) => _createTab(command: command),
      ),
    );
  }

  _PtyTab? get _activePty {
    if (_selectedKey == null || !_selectedKey!.startsWith('pty:')) return null;
    final id = _selectedKey!.substring(4);
    for (final t in _tabs) {
      if (t.id == id) return t;
    }
    return null;
  }

  AgentTerminalEntry? _activeAgent(HarvController c) {
    if (_selectedKey == null || !_selectedKey!.startsWith('agent:')) return null;
    final sid = _selectedKey!.substring(6);
    return c.agentTerminalFor(sid);
  }

  void _runSearch(String q, HarvController c) {
    final pty = _activePty;
    final agent = _activeAgent(c);
    final terminal = pty?.terminal ?? agent?.terminal;
    final tc = pty?.controller ?? (agent != null ? _controllerForAgent(agent.sessionId) : null);
    if (terminal == null || tc == null) return;

    if (pty != null) {
      pty.clearHighlights();
    } else if (agent != null) {
      for (final h in _agentHighlights[agent.sessionId] ?? const <TerminalHighlight>[]) {
        h.dispose();
      }
      _agentHighlights[agent.sessionId] = [];
    }

    _matches = 0;
    final query = q.trim();
    if (query.isNotEmpty) {
      final lines = terminal.lines;
      final count = lines.length;
      for (var i = 0; i < count && _matches < 500; i++) {
        final line = lines[i];
        final text = line.getText();
        if (text.isEmpty) continue;
        var from = text.toLowerCase().indexOf(query.toLowerCase());
        while (from >= 0 && _matches < 500) {
          try {
            final p1 = CellAnchor(from, owner: line);
            final p2 = CellAnchor(from + query.length, owner: line);
            final h = tc.highlight(p1: p1, p2: p2, color: const Color(0x80FFD54F));
            if (pty != null) {
              pty.highlights.add(h);
            } else if (agent != null) {
              _agentHighlights[agent.sessionId]!.add(h);
            }
            _matches++;
          } catch (_) {}
          from = text.toLowerCase().indexOf(query.toLowerCase(), from + query.length);
        }
      }
    }
    setState(() {});
  }

  TerminalController _controllerForAgent(String sid) =>
      _agentControllers.putIfAbsent(sid, () => TerminalController());

  void _sendKey(String data) {
    final pty = _activePty;
    if (pty == null) return;
    pty.terminal.textInput(data);
  }

  void _handleBuiltinChar(String ch) {
    final pty = _activePty;
    if (pty == null) return;
    if (_ctrlSticky && ch.length == 1) {
      final code = ch.toUpperCase().codeUnitAt(0);
      if (code >= 64 && code <= 95) {
        pty.terminal.textInput(String.fromCharCode(code - 64));
        setState(() => _ctrlSticky = false);
        return;
      }
      setState(() => _ctrlSticky = false);
    }
    pty.terminal.textInput(ch);
  }

  void _zoom(HarvController c, double delta) {
    final next = (c.settings.terminalFontSize + delta).clamp(9.0, 24.0);
    c.settings.setTerminalFontSize(next);
  }

  TerminalTheme _buildTerminalTheme(HarvisColors colors) {
    final isLight = colors.brightness == Brightness.light;
    return TerminalTheme(
      cursor: colors.primary,
      selection: colors.primary.withValues(alpha: 0.32),
      foreground: colors.text,
      background: colors.codeBackground,
      black: isLight ? const Color(0xFF24292F) : const Color(0xFF1B1F23),
      red: colors.danger,
      green: colors.success,
      yellow: colors.primary,
      blue: const Color(0xFF58A6FF),
      magenta: colors.secondary,
      cyan: const Color(0xFF39C5CF),
      white: colors.text,
      brightBlack: colors.textMuted,
      brightRed: colors.danger,
      brightGreen: colors.success,
      brightYellow: colors.warning,
      brightBlue: const Color(0xFF79C0FF),
      brightMagenta: const Color(0xFFD2A8FF),
      brightCyan: const Color(0xFF56D4DD),
      brightWhite: isLight ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
      searchHitBackground: colors.primary.withValues(alpha: 0.4),
      searchHitBackgroundCurrent: colors.primary,
      searchHitForeground: colors.onPrimary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final agentTerms = c.agentTerminals;
    var activePty = _activePty;
    var activeAgent = _activeAgent(c);
    if (activePty == null && activeAgent == null) {
      if (_tabs.isNotEmpty) {
        activePty = _tabs.last;
      } else if (agentTerms.isNotEmpty) {
        activeAgent = agentTerms.first;
      }
    }
    final isAgentReadOnly = activeAgent != null;
    final fontSize = c.settings.terminalFontSize;
    final builtinKb = c.settings.useBuiltinKeyboard;
    final termTheme = _buildTerminalTheme(colors);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Row(
          children: [
            Text('Terminal', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text)),
            if (isAgentReadOnly) ...[
              const SizedBox(width: 8),
              Pill(label: 'AGENT · READ-ONLY', color: colors.primary),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Search output',
            icon: Icon(Icons.search_rounded, size: 20, color: _showSearch ? colors.primary : colors.textMuted),
            onPressed: () {
              setState(() => _showSearch = !_showSearch);
              if (!_showSearch) _runSearch('', c);
            },
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(38, 38), padding: EdgeInsets.zero),
            onPressed: () => _zoom(c, -1),
            child: Text('A−', style: monoStyle(context, size: 13, color: colors.textMuted, weight: FontWeight.w700)),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(38, 38), padding: EdgeInsets.zero),
            onPressed: () => _zoom(c, 1),
            child: Text('A+', style: monoStyle(context, size: 13, color: colors.textMuted, weight: FontWeight.w700)),
          ),
          if (builtinKb && !isAgentReadOnly && activePty != null)
            IconButton(
              tooltip: _showBuiltinKb ? 'Hide keyboard' : 'Show keyboard',
              icon: Icon(Icons.keyboard_outlined, size: 20, color: _showBuiltinKb ? colors.primary : colors.textMuted),
              onPressed: () => _setBuiltinKb(!_showBuiltinKb),
            ),
          if (activeAgent != null)
            IconButton(
              tooltip: 'Close agent log',
              icon: Icon(Icons.close_rounded, size: 20, color: colors.textMuted),
              onPressed: () => _closeAgentTab(activeAgent!.sessionId),
            ),
          IconButton(tooltip: 'New terminal', icon: const Icon(Icons.add_rounded), onPressed: _newTabSheet),
        ],
      ),
      body: Column(
        children: [
          if (_tabs.isNotEmpty || agentTerms.isNotEmpty)
            Container(
              height: 40,
              decoration: BoxDecoration(
                color: colors.background,
                border: Border(bottom: BorderSide(color: colors.border)),
              ),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (var i = 0; i < _tabs.length; i++) ...[
                    _tabChip(
                      context,
                      icon: Icons.terminal_rounded,
                      label: _tabs[i].title,
                      selected: _selectedKey == 'pty:${_tabs[i].id}',
                      color: colors.primary,
                      onTap: () => setState(() => _selectedKey = 'pty:${_tabs[i].id}'),
                      onClose: () => _closeTab(i),
                    ),
                  ],
                  for (final a in agentTerms)
                    _tabChip(
                      context,
                      icon: a.active ? Icons.bolt_rounded : Icons.smart_toy_outlined,
                      label: 'Agent: ${a.title}',
                      selected: activeAgent?.sessionId == a.sessionId,
                      color: a.active ? colors.warning : colors.secondary,
                      readOnly: true,
                      onTap: () {
                        _setBuiltinKb(false);
                        setState(() => _selectedKey = 'agent:${a.sessionId}');
                      },
                      onClose: () => _closeAgentTab(a.sessionId),
                    ),
                ],
              ),
            ),
          if (_showSearch)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
              color: colors.surface,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      autofocus: !builtinKb,
                      style: monoStyle(context, size: 12.5),
                      decoration: const InputDecoration(hintText: 'Find in terminal…', isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 16)),
                      onChanged: (v) => _runSearch(v, c),
                      onSubmitted: (v) => _runSearch(v, c),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('$_matches', style: monoStyle(context, size: 11.5, color: colors.textMuted))),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 17,
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      _runSearch('', c);
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading && _tabs.isEmpty && agentTerms.isEmpty
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : (activePty == null && activeAgent == null)
                    ? EmptyState(
                        icon: Icons.terminal_rounded,
                        title: 'No terminal open',
                        subtitle: c.isSandbox ? 'Sandbox terminals echo commands locally.' : 'Start a ${c.settings.preferredShell} PTY on the desktop. It stays alive while the desktop runs.',
                        action: FilledButton.icon(onPressed: _newTabSheet, icon: const Icon(Icons.add_rounded), label: const Text('New terminal')),
                      )
                    : GestureDetector(
                        onScaleStart: (_) => _basePinchFont = fontSize,
                        onScaleUpdate: (d) {
                          if ((d.scale - 1.0).abs() > 0.06) {
                            c.settings.setTerminalFontSize((_basePinchFont * d.scale).clamp(9.0, 24.0));
                          }
                        },
                        child: Container(
                          color: colors.codeBackground,
                          child: activeAgent != null
                              ? TerminalView(
                                  activeAgent.terminal,
                                  controller: _controllerForAgent(activeAgent.sessionId),
                                  readOnly: true,
                                  padding: const EdgeInsets.all(10),
                                  theme: termTheme,
                                  textStyle: TerminalStyle(fontSize: fontSize, fontFamily: HarvisTheme.codeFont),
                                )
                              : TerminalView(
                                  activePty!.terminal,
                                  controller: activePty.controller,
                                  autofocus: !builtinKb,
                                  hardwareKeyboardOnly: builtinKb,
                                  onTapUp: builtinKb ? (_, __) => _setBuiltinKb(true) : null,
                                  padding: const EdgeInsets.all(10),
                                  theme: termTheme,
                                  textStyle: TerminalStyle(fontSize: fontSize, fontFamily: HarvisTheme.codeFont),
                                  onSecondaryTapDown: (_, __) => activePty!.controller.clearSelection(),
                                ),
                        ),
                      ),
          ),
          if (!isAgentReadOnly)
            _ExtraKeysBar(
              enabled: activePty != null,
              ctrlActive: _ctrlSticky,
              onToggleCtrl: () => setState(() => _ctrlSticky = !_ctrlSticky),
              onKey: _sendKey,
              onPaste: () async {
                final clip = await Clipboard.getData(Clipboard.kTextPlain);
                final txt = clip?.text ?? '';
                if (txt.isNotEmpty) _sendKey(txt);
              },
            ),
          if (builtinKb && !isAgentReadOnly && _showBuiltinKb)
            BuiltinKeyboard(
              onHide: () => _setBuiltinKb(false),
              onRawChar: _handleBuiltinChar,
              onRawBackspace: () => _sendKey('\x7f'),
              onRawEnter: () => _sendKey('\r'),
            ),
        ],
      ),
    );
  }

  Widget _tabChip(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool selected,
    required Color color,
    bool readOnly = false,
    required VoidCallback onTap,
    VoidCallback? onClose,
  }) {
    final colors = context.colors;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.only(left: 12, right: onClose == null ? 12 : 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: selected ? color : Colors.transparent, width: 2),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: selected ? color : colors.textMuted),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(context, size: 12, color: selected ? colors.text : colors.textMuted, weight: selected ? FontWeight.w600 : FontWeight.w400),
              ),
            ),
            if (readOnly) ...[
              const SizedBox(width: 5),
              Text('RO', style: monoStyle(context, size: 9.5, color: color, weight: FontWeight.w700)),
            ],
            if (onClose != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 14,
                tooltip: 'Close terminal',
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, color: colors.textMuted),
              ),
          ],
        ),
      ),
    );
  }
}

class _ExtraKeysBar extends StatelessWidget {
  final void Function(String) onKey;
  final VoidCallback onToggleCtrl;
  final VoidCallback onPaste;
  final bool ctrlActive;
  final bool enabled;
  const _ExtraKeysBar({
    required this.onKey,
    required this.onToggleCtrl,
    required this.onPaste,
    required this.ctrlActive,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final items = <({String label, String? seq, bool isCtrl, bool isPaste})>[
      (label: 'esc', seq: '\x1b', isCtrl: false, isPaste: false),
      (label: 'tab', seq: '\t', isCtrl: false, isPaste: false),
      (label: 'ctrl', seq: null, isCtrl: true, isPaste: false),
      (label: '^C', seq: '\x03', isCtrl: false, isPaste: false),
      (label: '^D', seq: '\x04', isCtrl: false, isPaste: false),
      (label: '^L', seq: '\x0c', isCtrl: false, isPaste: false),
      (label: '↑', seq: '\x1b[A', isCtrl: false, isPaste: false),
      (label: '↓', seq: '\x1b[B', isCtrl: false, isPaste: false),
      (label: '←', seq: '\x1b[D', isCtrl: false, isPaste: false),
      (label: '→', seq: '\x1b[C', isCtrl: false, isPaste: false),
      (label: '|', seq: '|', isCtrl: false, isPaste: false),
      (label: '~', seq: '~', isCtrl: false, isPaste: false),
      (label: '/', seq: '/', isCtrl: false, isPaste: false),
      (label: '-', seq: '-', isCtrl: false, isPaste: false),
      (label: 'paste', seq: null, isCtrl: false, isPaste: true),
    ];

    return Container(
      height: 46,
      decoration: BoxDecoration(color: colors.background, border: Border(top: BorderSide(color: colors.border))),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        itemCount: items.length,
        itemBuilder: (ctx, i) {
          final k = items[i];
          final on = k.isCtrl && ctrlActive;
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: !enabled
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      if (k.isCtrl) {
                        onToggleCtrl();
                      } else if (k.isPaste) {
                        onPaste();
                      } else if (k.seq != null) {
                        onKey(k.seq!);
                      }
                    },
              child: Container(
                alignment: Alignment.center,
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: on ? colors.primary : colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: on ? colors.primary : colors.border),
                ),
                child: Text(
                  k.label,
                  style: monoStyle(
                    context,
                    size: 12.5,
                    color: on ? colors.onPrimary : (enabled ? colors.text : colors.textFaint),
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NewTabSheet extends StatefulWidget {
  final String defaultCommand;
  final void Function(String? command) onStart;
  const _NewTabSheet({required this.defaultCommand, required this.onStart});
  @override
  State<_NewTabSheet> createState() => _NewTabSheetState();
}

class _NewTabSheetState extends State<_NewTabSheet> {
  late final TextEditingController _cmd = TextEditingController(
    text: widget.defaultCommand == 'default' ? '' : widget.defaultCommand,
  );

  @override
  void dispose() {
    _cmd.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader('New terminal', subtitle: 'Runs a PTY on the desktop in the current workspace'),
          TextField(
            controller: _cmd,
            autofocus: false,
            decoration: const InputDecoration(labelText: 'Shell / command', hintText: 'fish', prefixIcon: Icon(Icons.terminal_rounded)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in const ['fish', 'bash', 'zsh', 'htop', 'python3'])
                ChoiceChip(
                  label: Text(preset),
                  selected: _cmd.text.trim() == preset,
                  onSelected: (_) => setState(() => _cmd.text = preset),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () {
              final c = _cmd.text.trim();
              Navigator.pop(context);
              widget.onStart(c.isEmpty ? null : c);
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text('Start terminal', style: TextStyle(color: colors.onPrimary)),
          ),
        ],
      ),
    );
  }
}
