import 'dart:async';

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import '../core/theme.dart';
import '../protocol/models.dart';
import '../protocol/transport.dart';
import '../state/controller.dart';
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

/// xterm WebSocket PTY with tabs, live resize, search and extra keys.
class TerminalPage extends StatefulWidget {
  const TerminalPage({super.key});
  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final List<_PtyTab> _tabs = [];
  int _active = 0;
  bool _loading = true;
  bool _showSearch = false;
  final TextEditingController _search = TextEditingController();
  int _matches = 0;
  int _tabCounter = 0;

  @override
  void initState() {
    super.initState();
    _loading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final c = AppScope.read(context);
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
    if (_tabs.isEmpty) await _createTab();
  }

  Future<void> _attachExisting(PtyInfo p) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    final tab = _newTabObject(p.id, p.title.isEmpty ? 'shell' : p.title);
    try {
      final sock = await t.connectPty(p.id, rows: 30, cols: 100, directory: c.workspace);
      _wire(tab, sock, t);
      if (mounted) setState(() => _tabs.add(tab));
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
    terminal.onResize = (w, h, pw, ph) {
      tab.socket?.resize(h, w);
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
    sock.resize(30, 100);
  }

  Future<void> _createTab({String? command, String? title}) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    setState(() => _loading = true);
    try {
      _tabCounter++;
      final pty = await t.createPty(command: command, cwd: c.workspace, directory: c.workspace, title: title ?? 'shell $_tabCounter');
      final tab = _newTabObject(pty.id, pty.title.isEmpty ? 'shell $_tabCounter' : pty.title);
      final sock = await t.connectPty(pty.id, rows: 30, cols: 100, directory: c.workspace);
      _wire(tab, sock, t);
      if (!mounted) return;
      setState(() {
        _tabs.add(tab);
        _active = _tabs.length - 1;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open terminal: $e'), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _closeTab(int index) async {
    final tab = _tabs[index];
    final c = AppScope.read(context);
    final t = c.transport;
    final dir = c.workspace;
    setState(() {
      _tabs.removeAt(index);
      if (_active >= _tabs.length) _active = _tabs.isEmpty ? 0 : _tabs.length - 1;
    });
    tab.dispose();
    try {
      if (t != null) await t.deletePty(tab.id, directory: dir);
    } catch (_) {}
  }

  Future<void> _newTabSheet() async {
    final colors = context.colors;
    final cmd = TextEditingController();
    await showAppSheet<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader('New terminal', subtitle: 'Runs a PTY on the desktop in the current workspace'),
              TextField(controller: cmd, autofocus: false, decoration: const InputDecoration(labelText: 'Command (optional)', hintText: 'bash', prefixIcon: Icon(Icons.terminal_rounded))),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in const ['bash', 'zsh', 'fish', 'htop', 'python3'])
                    ChoiceChip(
                      label: Text(preset),
                      selected: cmd.text.trim() == preset,
                      onSelected: (_) {
                        setS(() => cmd.text = preset);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                onPressed: () {
                  final c = cmd.text.trim();
                  Navigator.pop(ctx);
                  _createTab(command: c.isEmpty ? null : c);
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text('Start terminal', style: TextStyle(color: colors.onPrimary)),
              ),
            ],
          ),
        ),
      ),
    );
    cmd.dispose();
  }

  void _runSearch(String q) {
    final tab = _tabs.isEmpty ? null : _tabs[_active];
    if (tab == null) return;
    tab.clearHighlights();
    _matches = 0;
    final query = q.trim();
    if (query.isNotEmpty) {
      final lines = tab.terminal.lines;
      final count = lines.length;
      for (var i = 0; i < count; i++) {
        final line = lines[i];
        final text = line.getText();
        if (text.isEmpty) continue;
        var from = text.toLowerCase().indexOf(query.toLowerCase());
        while (from >= 0) {
          try {
            final p1 = CellAnchor(from, owner: line);
            final p2 = CellAnchor(from + query.length, owner: line);
            tab.highlights.add(tab.controller.highlight(p1: p1, p2: p2, color: const Color(0x80FFD54F)));
            _matches++;
          } catch (_) {}
          from = text.toLowerCase().indexOf(query.toLowerCase(), from + query.length);
        }
      }
    }
    setState(() {});
  }

  void _sendKey(String data) {
    if (_tabs.isEmpty) return;
    _tabs[_active].terminal.textInput(data);
  }

  @override
  void dispose() {
    for (final t in _tabs) {
      t.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final tab = _tabs.isEmpty ? null : _tabs[_active];
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text('Terminal', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text)),
        actions: [
          IconButton(tooltip: 'Search', icon: Icon(Icons.search_rounded, color: _showSearch ? colors.primary : colors.textMuted), onPressed: () { setState(() => _showSearch = !_showSearch); if (!_showSearch) _runSearch(''); }),
          IconButton(tooltip: 'Keyboard extras', icon: const Icon(Icons.keyboard_alt_outlined), onPressed: () {
            if (tab != null) {
              tab.terminal.textInput(' ');
            }
          }),
          IconButton(tooltip: 'New terminal', icon: const Icon(Icons.add_rounded), onPressed: _newTabSheet),
        ],
      ),
      body: Column(
        children: [
          if (_tabs.isNotEmpty)
            Container(
              height: 38,
              decoration: BoxDecoration(color: colors.surface, border: Border(bottom: BorderSide(color: colors.border))),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _tabs.length,
                itemBuilder: (ctx, i) {
                  final t = _tabs[i];
                  final on = i == _active;
                  return InkWell(
                    onTap: () => setState(() => _active = i),
                    child: Container(
                      padding: const EdgeInsets.only(left: 12, right: 4),
                      decoration: BoxDecoration(color: on ? colors.background : Colors.transparent, border: Border(bottom: BorderSide(color: on ? colors.primary : Colors.transparent, width: 2))),
                      child: Row(
                        children: [
                          Icon(Icons.terminal_rounded, size: 14, color: on ? colors.primary : colors.textMuted),
                          const SizedBox(width: 6),
                          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12, color: on ? colors.text : colors.textMuted))),
                          IconButton(visualDensity: VisualDensity.compact, iconSize: 14, tooltip: 'Close terminal', onPressed: () => _closeTab(i), icon: Icon(Icons.close_rounded, color: colors.textMuted)),
                        ],
                      ),
                    ),
                  );
                },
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
                      autofocus: true,
                      style: monoStyle(context, size: 12.5),
                      decoration: const InputDecoration(hintText: 'Find in terminal…', isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 16)),
                      onChanged: _runSearch,
                      onSubmitted: _runSearch,
                    ),
                  ),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('$_matches', style: monoStyle(context, size: 11.5, color: colors.textMuted))),
                  IconButton(visualDensity: VisualDensity.compact, iconSize: 17, tooltip: 'Clear search', onPressed: () { _search.clear(); _runSearch(''); }, icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
          Expanded(
            child: _loading && _tabs.isEmpty
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _tabs.isEmpty
                    ? EmptyState(
                        icon: Icons.terminal_rounded,
                        title: 'No terminal open',
                        subtitle: c.isSandbox ? 'Sandbox terminals echo commands locally.' : 'Start a PTY on the desktop. It stays alive while the desktop runs.',
                        action: FilledButton.icon(onPressed: _newTabSheet, icon: const Icon(Icons.add_rounded), label: const Text('New terminal')),
                      )
                    : IndexedStack(
                        index: _active,
                        children: [
                          for (final t in _tabs)
                            Container(
                              color: colors.codeBackground,
                              child: TerminalView(
                                t.terminal,
                                controller: t.controller,
                                autofocus: true,
                                padding: const EdgeInsets.all(8),
                                theme: TerminalThemes.defaultTheme,
                                textStyle: const TerminalStyle(fontSize: 12, fontFamily: HarvisTheme.codeFont),
                                onSecondaryTapDown: (details, offset) {
                                  t.controller.clearSelection();
                                },
                              ),
                            ),
                        ],
                      ),
          ),
          _ExtraKeysBar(onKey: _sendKey, enabled: tab != null),
        ],
      ),
    );
  }
}

class _ExtraKeysBar extends StatelessWidget {
  final void Function(String) onKey;
  final bool enabled;
  const _ExtraKeysBar({required this.onKey, required this.enabled});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final keys = <(String, String)>[
      ('ESC', '\x1b'),
      ('TAB', '\t'),
      ('CTRL-C', '\x03'),
      ('CTRL-D', '\x04'),
      ('CTRL-Z', '\x1a'),
      ('CTRL-L', '\x0c'),
      ('↑', '\x1b[A'),
      ('↓', '\x1b[B'),
      ('→', '\x1b[C'),
      ('←', '\x1b[D'),
      ('|', '|'),
      ('~', '~'),
      ('/', '/'),
      ('-', '-'),
      ('_', '_'),
      (':', ':'),
      (';', ';'),
      ('&', '&'),
      ('"', '"'),
      ("'", "'"),
      ('\$', '\$'),
    ];
    return Container(
      height: 42,
      decoration: BoxDecoration(color: colors.surface, border: Border(top: BorderSide(color: colors.border))),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        itemCount: keys.length,
        itemBuilder: (ctx, i) {
          final k = keys[i];
          return Padding(
            padding: const EdgeInsets.only(right: 5),
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: enabled ? () => onKey(k.$2) : null,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(7), border: Border.all(color: colors.border)),
                child: Text(k.$1, style: monoStyle(context, size: 11.5, color: enabled ? colors.text : colors.textFaint, weight: FontWeight.w600)),
              ),
            ),
          );
        },
      ),
    );
  }
}
