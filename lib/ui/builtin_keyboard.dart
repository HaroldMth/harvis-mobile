import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;

import '../core/theme.dart';
import 'harvis_icons.dart';

/// In-app keyboard modeled on the `keyboard.html` reference deck.
///
/// Edits a [TextEditingController] (chat composer) when [controller] is set;
/// otherwise emits raw bytes through [onRawChar] / [onRawBackspace] / [onRawEnter]
/// for terminal PTYs. Keys act on pointer-down so fast taps are never dropped.
class BuiltinKeyboard extends StatefulWidget {
  final TextEditingController? controller;
  final VoidCallback? onHide;
  final VoidCallback? onEnter;
  final void Function(String char)? onRawChar;
  final VoidCallback? onRawBackspace;
  final VoidCallback? onRawEnter;

  const BuiltinKeyboard({
    super.key,
    this.controller,
    this.onHide,
    this.onEnter,
    this.onRawChar,
    this.onRawBackspace,
    this.onRawEnter,
  });

  @override
  State<BuiltinKeyboard> createState() => _BuiltinKeyboardState();
}

/// Loads the key sounds once and replays them from small player pools.
class _Sounds {
  static final Map<String, AudioPool> _pools = {};
  static bool _loading = false;

  static Future<void> load() async {
    if (_loading) return;
    _loading = true;
    try {
      // mixWithOthers: typing must not pause the user's music.
      final audioContext = AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build();
      for (final name in ['key', 'space', 'del', 'enter']) {
        if (_pools.containsKey(name)) continue;
        _pools[name] = await AudioPool.create(
          source: AssetSource('sounds/$name.wav'),
          maxPlayers: 4,
          playerMode: PlayerMode.lowLatency,
          audioContext: audioContext,
        );
      }
    } catch (e) {
      debugPrint('Keyboard sounds unavailable: $e');
      _loading = false; // try again next time the keyboard opens
    }
  }

  static Future<void> play(String name) async {
    try {
      final stop = await _pools[name]?.start();
      // Low latency players don't report completion, so hand them back ourselves.
      if (stop != null) Timer(const Duration(milliseconds: 200), stop);
    } catch (e) {
      debugPrint('Keyboard sound failed: $e');
    }
  }
}

enum _Page { abc, sym, emoji }

enum _Look { key, num, fn, term, bar, space, enter, emoji }

class _Spec {
  const _Spec(this.id, {this.flex = 1, this.look = _Look.key});
  final String id;
  final double flex;
  final _Look look;
}

const _letters = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
const _symbols = ['@#\$%&-+()=', '*"\':;!?_\\', '{}[]<>^'];
const _termKeys = ['esc', 'tab', '/', '|', '~', 'left', 'up', 'down', 'right'];
const _emojiRows = [
  ['😀', '😂', '🥹', '😊', '😍', '😎', '🤔', '😴'],
  ['👍', '👎', '👏', '🙏', '💪', '👀', '🤝', '✌️'],
  ['🔥', '✨', '🎉', '❤️', '💯', '✅', '❌', '⚠️'],
  ['💻', '📱', '🐛', '🚀', '🛠️', '📁', '🔒', '☕'],
];
const _accents = {
  'a': 'à',
  'e': 'é',
  'i': 'î',
  'o': 'ô',
  'u': 'ù',
  'c': 'ç',
  'n': 'ñ',
  '.': '?',
  ',': '!',
};
const _arrowSeq = {
  'left': '\x1b[D',
  'right': '\x1b[C',
  'up': '\x1b[A',
  'down': '\x1b[B',
};

class _BuiltinKeyboardState extends State<BuiltinKeyboard> {
  int _shift = 0; // 0 off, 1 one-shot, 2 caps lock
  _Page _page = _Page.abc;
  Timer? _repeatDelay;
  Timer? _repeatTick;
  Timer? _holdTimer;
  String? _repeatOwner;
  String? _holdOwner;
  final List<(TextEditingValue, String)> _undo = []; // (before, text after)

  @override
  void initState() {
    super.initState();
    _Sounds.load();
  }

  @override
  void didUpdateWidget(BuiltinKeyboard old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) _undo.clear();
  }

  @override
  void dispose() {
    _stopRepeat();
    _holdTimer?.cancel();
    super.dispose();
  }

  void _stopRepeat() {
    _repeatDelay?.cancel();
    _repeatTick?.cancel();
    _repeatOwner = null;
  }

  /// Only the key that started a timer may stop it.
  void _release(String id) {
    if (_repeatOwner == id) _stopRepeat();
    if (_holdOwner == id) _holdTimer?.cancel();
  }

  void _startRepeat(String id, VoidCallback fn) {
    _stopRepeat();
    _repeatOwner = id;
    fn();
    _repeatDelay = Timer(const Duration(milliseconds: 380), () {
      _repeatTick = Timer.periodic(const Duration(milliseconds: 60), (_) => fn());
    });
  }

  TextSelection _selection(TextEditingController c) =>
      c.selection.isValid ? c.selection : TextSelection.collapsed(offset: c.text.length);

  /// Replaces [start]..[end] and remembers the old value for undo.
  void _edit(int start, int end, String text, {bool record = true}) {
    final c = widget.controller!;
    final before = c.value;
    final next = c.text.replaceRange(start, end, text);
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    if (!record) return;
    _undo.add((before, next));
    if (_undo.length > 100) _undo.removeAt(0);
  }

  void _insert(String text) {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call(text);
      return;
    }
    final sel = _selection(c);
    _edit(sel.start, sel.end, text);
  }

  void _backspace() {
    final c = widget.controller;
    if (c == null) {
      widget.onRawBackspace?.call();
      return;
    }
    final sel = _selection(c);
    if (!sel.isCollapsed) {
      _edit(sel.start, sel.end, '');
    } else if (sel.start > 0) {
      // Remove a whole visible character, so emoji are never split.
      final n = c.text.substring(0, sel.start).characters.last.length;
      _edit(sel.start - n, sel.start, '');
    }
  }

  void _undoLast() {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call('\x1f'); // readline-style undo
      return;
    }
    if (_undo.isEmpty) return;
    final (before, after) = _undo.removeLast();
    // If the app changed the text (e.g. message sent), the history is stale.
    if (c.text != after) {
      _undo.clear();
      return;
    }
    c.value = before;
  }

  void _notice(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1100),
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Copies the selection, or the whole message when nothing is selected.
  Future<void> _copy() async {
    final c = widget.controller;
    if (c == null) return;
    final sel = _selection(c);
    final text = sel.isCollapsed ? c.text : sel.textInside(c.text);
    if (text.isEmpty) return _notice('Nothing to copy');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _notice('Copied');
  }

  /// Pastes at the cursor, replacing any selection.
  Future<void> _paste() async {
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted) return;
      if (text == null || text.isEmpty) return _notice('Clipboard is empty');
      // Terminals expect a carriage return for each new line.
      _insert(widget.controller == null ? text.replaceAll(RegExp(r'\r?\n'), '\r') : text);
    } catch (e) {
      if (mounted) _notice('Could not read the clipboard');
    }
  }

  void _selectAll() {
    final c = widget.controller;
    if (c == null) return;
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  /// Cursor offset after moving one step in [dir] (controller mode only).
  int _moved(String t, int i, String dir) {
    switch (dir) {
      case 'left':
        return i == 0 ? 0 : i - t.substring(0, i).characters.last.length;
      case 'right':
        return i >= t.length ? t.length : i + t.substring(i).characters.first.length;
      case 'up':
        final start = i == 0 ? 0 : t.lastIndexOf('\n', i - 1) + 1;
        if (start == 0) return 0;
        final prevEnd = start - 1;
        final prevStart = prevEnd == 0 ? 0 : t.lastIndexOf('\n', prevEnd - 1) + 1;
        return _snap(t, (prevStart + i - start).clamp(prevStart, prevEnd));
      case 'down':
        final nl = t.indexOf('\n', i);
        if (nl < 0) return t.length;
        final nextStart = nl + 1;
        var nextEnd = t.indexOf('\n', nextStart);
        if (nextEnd < 0) nextEnd = t.length;
        final col = i - (i == 0 ? 0 : t.lastIndexOf('\n', i - 1) + 1);
        return _snap(t, (nextStart + col).clamp(nextStart, nextEnd));
    }
    return i;
  }

  /// Moves an offset back to the nearest whole-character boundary.
  int _snap(String t, int offset) {
    var boundary = 0;
    for (final ch in t.characters) {
      if (boundary + ch.length > offset) break;
      boundary += ch.length;
    }
    return boundary;
  }

  void _arrow(String dir) {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call(_arrowSeq[dir]!);
      return;
    }
    final i = _selection(c).extentOffset;
    c.selection = TextSelection.collapsed(offset: _moved(c.text, i, dir));
  }

  void _esc() {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call('\x1b');
    } else {
      widget.onHide?.call();
    }
  }

  void _tab() {
    if (widget.controller == null) {
      widget.onRawChar?.call('\t');
    } else {
      _insert('  ');
    }
  }

  void _enter() {
    if (widget.controller == null) {
      if (widget.onRawEnter != null) {
        widget.onRawEnter!();
      } else {
        widget.onRawChar?.call('\r');
      }
    } else if (widget.onEnter != null) {
      widget.onEnter!();
    } else {
      _insert('\n');
    }
  }

  void _char(String id, String ch, ValueChanged<String> setTip) {
    final upper = _shift != 0 && _page == _Page.abc;
    final typed = upper ? ch.toUpperCase() : ch;
    _insert(typed);
    if (_shift == 1) setState(() => _shift = 0);
    final accent = _page == _Page.abc ? _accents[ch] : null;
    if (accent == null) return;
    // Holding a key swaps the letter for its accented form.
    _holdOwner = id;
    _holdTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      final swapped = upper ? accent.toUpperCase() : accent;
      final c = widget.controller;
      if (c == null) {
        widget.onRawBackspace?.call();
        widget.onRawChar?.call(swapped);
      } else {
        final end = _selection(c).end;
        if (end < typed.length || c.text.substring(end - typed.length, end) != typed) return;
        _edit(end - typed.length, end, swapped, record: false);
        if (_undo.isNotEmpty) _undo.last = (_undo.last.$1, c.text);
      }
      setTip(swapped);
      HapticFeedback.mediumImpact();
    });
  }

  void _down(String id, ValueChanged<String> setTip) {
    _holdTimer?.cancel(); // a new press ends any pending accent
    HapticFeedback.selectionClick();
    _Sounds.play(switch (id) {
      'space' => 'space',
      'del' => 'del',
      'enter' => 'enter',
      _ => 'key',
    });
    switch (id) {
      case 'shift':
        setState(() => _shift = (_shift + 1) % 3);
      case 'del':
        _startRepeat(id, _backspace);
      case 'left' || 'right' || 'up' || 'down':
        _startRepeat(id, () => _arrow(id));
      case 'enter':
        _enter();
      case 'hide':
        widget.onHide?.call();
      case 'emoji':
        setState(() => _page = _page == _Page.emoji ? _Page.abc : _Page.emoji);
      case 'sym':
        setState(() => _page = _Page.sym);
      case 'abc':
        setState(() => _page = _Page.abc);
      case 'esc':
        _esc();
      case 'tab':
        _tab();
      case 'copy':
        _copy();
      case 'paste':
        _paste();
      case 'all':
        _selectAll();
      case 'gap':
        break;
      case 'undo':
        _undoLast();
      case 'space':
        _char(id, ' ', setTip);
      default:
        _char(id, id, setTip);
    }
  }

  String _label(String id, bool upper) {
    if (id == 'space') return 'HARVIS';
    if (id == 'sym') return '?123';
    return upper && id.length == 1 ? id.toUpperCase() : id;
  }

  String? _icon(String id) => switch (id) {
        'shift' => _shift == 2 ? 'caps' : 'shift',
        'del' || 'enter' || 'emoji' || 'copy' || 'paste' || 'all' || 'undo' || 'hide' => id,
        'left' || 'right' || 'up' || 'down' => id,
        _ => null,
      };

  List<List<_Spec>> _layout() {
    final rows = <List<_Spec>>[
      [for (final k in ['emoji', if (widget.controller != null) ...['all', 'copy'], 'paste', 'undo', 'hide'])
          _Spec(k, look: _Look.bar)],
      [for (final k in _termKeys) _Spec(k, look: _Look.term)],
    ];
    if (_page == _Page.emoji) {
      for (final r in _emojiRows) {
        rows.add([for (final e in r) _Spec(e, look: _Look.emoji)]);
      }
      rows.add(const [
        _Spec('abc', flex: 1.5, look: _Look.fn),
        _Spec('space', flex: 5, look: _Look.space),
        _Spec('del', flex: 1.5, look: _Look.fn),
      ]);
      return rows;
    }
    final l = _page == _Page.abc ? _letters : _symbols;
    rows.add([for (final k in '1234567890'.split('')) _Spec(k, look: _Look.num)]);
    rows.add([for (final k in l[0].split('')) _Spec(k)]);
    rows.add([
      const _Spec('gap', flex: 0.5),
      for (final k in l[1].split('')) _Spec(k),
      const _Spec('gap', flex: 0.5),
    ]);
    rows.add([
      const _Spec('shift', flex: 1.5, look: _Look.fn),
      for (final k in l[2].split('')) _Spec(k),
      const _Spec('del', flex: 1.5, look: _Look.fn),
    ]);
    rows.add([
      _Spec(_page == _Page.abc ? 'sym' : 'abc', flex: 1.5, look: _Look.fn),
      const _Spec(','),
      const _Spec('space', flex: 5, look: _Look.space),
      const _Spec('.'),
      const _Spec('enter', flex: 1.5, look: _Look.enter),
    ]);
    return rows;
  }

  Widget _keyFor(_Spec s, HarvisColors c) {
    if (s.id == 'gap') return const SizedBox.shrink();
    final upper = _shift != 0 && _page == _Page.abc;
    // Emoji are more than one code unit long, so count visible characters.
    final isChar = s.id.characters.length == 1;
    return _KeyCap(
      key: ValueKey('${_page.name}:${s.id}'),
      label: _label(s.id, upper),
      icon: _icon(s.id),
      look: s.look,
      active: (s.id == 'shift' && _shift != 0) || (s.id == 'emoji' && _page == _Page.emoji),
      tip: isChar ? _label(s.id, upper) : null,
      alt: isChar && _page == _Page.abc ? _accents[s.id] : null,
      colors: c,
      onDown: (setTip) => _down(s.id, setTip),
      onUp: () => _release(s.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      ),
      padding: EdgeInsets.fromLTRB(3, 2, 3, 4 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in _layout())
            Row(
              children: [
                for (final s in row) Expanded(flex: (s.flex * 10).round(), child: _keyFor(s, c)),
              ],
            ),
        ],
      ),
    );
  }
}

class _KeyCap extends StatefulWidget {
  final String label;
  final String? icon;
  final _Look look;
  final bool active;
  final String? tip;
  final String? alt;
  final HarvisColors colors;
  final void Function(ValueChanged<String> setTip) onDown;
  final VoidCallback onUp;

  const _KeyCap({
    super.key,
    required this.label,
    required this.icon,
    required this.look,
    required this.active,
    required this.tip,
    required this.alt,
    required this.colors,
    required this.onDown,
    required this.onUp,
  });

  @override
  State<_KeyCap> createState() => _KeyCapState();
}

class _KeyCapState extends State<_KeyCap> {
  bool _down = false;
  OverlayEntry? _tip;
  String _tipText = '';

  @override
  void dispose() {
    widget.onUp();
    _hideTip();
    super.dispose();
  }

  void _press() {
    setState(() => _down = true);
    final tip = widget.tip; // read before onDown can change shift
    widget.onDown(_updateTip);
    if (tip != null) _showTip(tip);
  }

  void _release() {
    _hideTip();
    if (mounted && _down) setState(() => _down = false);
    widget.onUp();
  }

  void _updateTip(String text) {
    _tipText = text;
    _tip?.markNeedsBuild();
  }

  void _showTip(String text) {
    _hideTip();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject();
    if (overlay == null || box is! RenderBox || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context).width;
    final left = (origin.dx + box.size.width / 2 - 24).clamp(4.0, screen - 52);
    final colors = widget.colors;
    _tipText = text;
    _tip = OverlayEntry(
      builder: (_) => Positioned(
        left: left,
        top: origin.dy - 54,
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.6, end: 1),
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, alignment: Alignment.bottomCenter, child: child),
            // Builder so a held accent can refresh the text.
            child: Builder(
              builder: (_) => Material(
                color: colors.primary,
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 48,
                  height: 52,
                  child: Center(
                    child: Text(
                      _tipText,
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: colors.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_tip!);
  }

  void _hideTip() {
    _tip?.remove();
    _tip = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final look = widget.look;
    final accent = look == _Look.enter || widget.active;
    final muted = look == _Look.bar || look == _Look.space;
    final fg = accent ? c.onPrimary : (muted ? c.textMuted : c.text);

    var bg = accent
        ? c.primary
        : look == _Look.bar
            ? Colors.transparent
            : (look == _Look.fn || look == _Look.term)
                ? c.surface
                : c.surfaceHigh;
    if (_down && !accent) bg = Color.alphaBlend(c.primary.withValues(alpha: 0.22), bg);

    final height = look == _Look.term ? 34.0 : (look == _Look.num || look == _Look.bar ? 38.0 : 44.0);
    final size = switch (look) {
      _Look.num => 16.0,
      _Look.fn || _Look.space => 13.0,
      _Look.term => 12.0,
      _Look.emoji => 22.0,
      _ => 19.0,
    };

    final face = widget.icon != null
        ? HarvIcon(widget.icon!, size: 21, color: fg)
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              widget.label,
              maxLines: 1,
              style: TextStyle(
                fontSize: size,
                color: fg,
                fontWeight: accent ? FontWeight.w700 : FontWeight.w500,
                fontFamily: look == _Look.term ? 'monospace' : null,
              ),
            ),
          );

    const names = {'del': 'Backspace', 'emoji': 'Emoji', 'all': 'Select all', 'hide': 'Hide keyboard'};
    return Semantics(
      button: true,
      label: names[widget.icon] ?? widget.icon ?? widget.label,
      excludeSemantics: true,
      onTap: () {
        _press();
        _release();
      },
      child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      // Padding is inside the Listener, so the gaps between keys are tappable.
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 4),
        child: AnimatedScale(
          scale: _down ? 0.94 : 1,
          duration: Duration(milliseconds: _down ? 50 : 220),
          curve: _down ? Curves.easeOut : Curves.easeOutBack,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            height: height,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              boxShadow: look == _Look.bar
                  ? null
                  : const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 1))],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                face,
                if (widget.alt != null)
                  Positioned(
                    top: 2,
                    right: 4,
                    child: Text(widget.alt!, style: TextStyle(fontSize: 9, color: c.textMuted)),
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}