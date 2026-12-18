import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/theme.dart';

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

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  void _stopRepeat() {
    _repeatDelay?.cancel();
    _repeatTick?.cancel();
    _holdTimer?.cancel();
    _repeatDelay = null;
    _repeatTick = null;
    _holdTimer = null;
  }

  void _startRepeat(VoidCallback fn) {
    _stopRepeat();
    fn();
    _repeatDelay = Timer(const Duration(milliseconds: 380), () {
      _repeatTick = Timer.periodic(const Duration(milliseconds: 60), (_) {
        if (!mounted) {
          _stopRepeat();
          return;
        }
        fn();
      });
    });
  }

  int _clampInt(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

  void _insert(String text) {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call(text);
      return;
    }
    final current = c.text;
    final sel = c.selection;
    final start = sel.isValid ? _clampInt(sel.start, 0, current.length) : current.length;
    final end = sel.isValid ? _clampInt(sel.end, 0, current.length) : current.length;
    final next = current.replaceRange(start, end, text);
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  void _backspace() {
    final c = widget.controller;
    if (c == null) {
      widget.onRawBackspace?.call();
      return;
    }
    final current = c.text;
    if (current.isEmpty) return;
    final sel = c.selection;
    final start = sel.isValid ? _clampInt(sel.start, 0, current.length) : current.length;
    final end = sel.isValid ? _clampInt(sel.end, 0, current.length) : current.length;
    if (start != end) {
      c.value = TextEditingValue(
        text: current.replaceRange(start, end, ''),
        selection: TextSelection.collapsed(offset: start),
      );
      return;
    }
    if (start <= 0) return;
    c.value = TextEditingValue(
      text: current.replaceRange(start - 1, start, ''),
      selection: TextSelection.collapsed(offset: start - 1),
    );
  }

  /// Cursor offset after moving one step in [dir] (controller mode only).
  int _moved(String t, int i, String dir) {
    switch (dir) {
      case 'left':
        return _clampInt(i - 1, 0, t.length);
      case 'right':
        return _clampInt(i + 1, 0, t.length);
      case 'up':
        final start = i == 0 ? 0 : t.lastIndexOf('\n', i - 1) + 1;
        if (start == 0) return i;
        final prevEnd = start - 1;
        final prevStart = prevEnd == 0 ? 0 : t.lastIndexOf('\n', prevEnd - 1) + 1;
        return _clampInt(prevStart + (i - start), prevStart, prevEnd);
      case 'down':
        final nl = t.indexOf('\n', i);
        if (nl < 0) return i;
        final nextStart = nl + 1;
        var nextEnd = t.indexOf('\n', nextStart);
        if (nextEnd < 0) nextEnd = t.length;
        final col = i - (i == 0 ? 0 : t.lastIndexOf('\n', i - 1) + 1);
        return _clampInt(nextStart + col, nextStart, nextEnd);
    }
    return i;
  }

  void _arrow(String dir) {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call(_arrowSeq[dir]!);
      return;
    }
    final text = c.text;
    final sel = c.selection;
    final i = sel.isValid ? _clampInt(sel.baseOffset, 0, text.length) : text.length;
    c.selection = TextSelection.collapsed(offset: _moved(text, i, dir));
  }

  void _esc() {
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call('\x1b');
      return;
    }
    c.selection = TextSelection.collapsed(offset: c.text.length);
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
      return;
    }
    if (widget.onEnter != null) {
      widget.onEnter!();
    } else {
      _insert('\n');
    }
  }

  void _char(String ch) {
    final upper = _shift != 0 && _page == _Page.abc;
    _insert(upper ? ch.toUpperCase() : ch);
    if (_shift == 1) setState(() => _shift = 0);
    final accent = _page == _Page.abc ? _accents[ch] : null;
    if (accent != null) {
      // Holding a key swaps the letter for its accented form.
      _holdTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted) return;
        _backspace();
        _insert(upper ? accent.toUpperCase() : accent);
        HapticFeedback.mediumImpact();
      });
    }
  }

  void _down(String id) {
    HapticFeedback.selectionClick();
    switch (id) {
      case 'shift':
        setState(() => _shift = (_shift + 1) % 3);
        return;
      case 'del':
        _startRepeat(_backspace);
        return;
      case 'left':
      case 'right':
      case 'up':
      case 'down':
        _startRepeat(() => _arrow(id));
        return;
      case 'enter':
        _enter();
        return;
      case 'hide':
        widget.onHide?.call();
        return;
      case 'emoji':
        setState(() => _page = _page == _Page.emoji ? _Page.abc : _Page.emoji);
        return;
      case 'sym':
        setState(() => _page = _Page.sym);
        return;
      case 'abc':
        setState(() => _page = _Page.abc);
        return;
      case 'esc':
        _esc();
        return;
      case 'tab':
        _tab();
        return;
      case 'space':
        _char(' ');
        return;
    }
    _char(id);
  }

  String _label(String id, bool upper) {
    switch (id) {
      case 'space':
        return 'HARVIS';
      case 'sym':
        return '?123';
    }
    return upper && id.length == 1 ? id.toUpperCase() : id;
  }

  IconData? _icon(String id) {
    switch (id) {
      case 'shift':
        return _shift == 2
            ? Icons.keyboard_capslock
            : _shift == 1
                ? Icons.arrow_upward
                : Icons.keyboard_arrow_up;
      case 'del':
        return Icons.backspace_outlined;
      case 'enter':
        return Icons.keyboard_return;
      case 'emoji':
        return Icons.emoji_emotions_outlined;
      case 'hide':
        return Icons.keyboard_hide_outlined;
      case 'left':
        return Icons.chevron_left;
      case 'right':
        return Icons.chevron_right;
      case 'up':
        return Icons.expand_less;
      case 'down':
        return Icons.expand_more;
    }
    return null;
  }

  List<List<_Spec>> _layout() {
    final rows = <List<_Spec>>[
      [const _Spec('emoji', look: _Look.bar), const _Spec('hide', look: _Look.bar)],
      [for (final k in _termKeys) _Spec(k, look: _Look.term)],
    ];
    if (_page == _Page.emoji) {
      for (final r in _emojiRows) {
        rows.add([for (final e in r) _Spec(e, look: _Look.emoji)]);
      }
      rows.add([
        const _Spec('abc', flex: 1.5, look: _Look.fn),
        const _Spec('space', flex: 5, look: _Look.space),
        const _Spec('del', flex: 1.5, look: _Look.fn),
      ]);
      return rows;
    }
    final l = _page == _Page.abc ? _letters : _symbols;
    rows.add([for (final k in '1234567890'.split('')) _Spec(k, look: _Look.num)]);
    rows.add([for (final k in l[0].split('')) _Spec(k)]);
    rows.add([for (final k in l[1].split('')) _Spec(k)]);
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

  _KeyCap _keyFor(_Spec s, HarvisColors c) {
    final upper = _shift != 0 && _page == _Page.abc;
    final isChar = s.id.length == 1;
    return _KeyCap(
      key: ValueKey('${_page.name}:${s.id}'),
      label: _label(s.id, upper),
      icon: _icon(s.id),
      look: s.look,
      active: (s.id == 'shift' && _shift != 0) || (s.id == 'emoji' && _page == _Page.emoji),
      tip: isChar && s.look != _Look.bar ? _label(s.id, upper) : null,
      alt: isChar && _page == _Page.abc ? _accents[s.id] : null,
      colors: c,
      onDown: () => _down(s.id),
      onUp: _stopRepeat,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final rows = _layout();

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      ),
      padding: EdgeInsets.fromLTRB(3, 6, 3, 8 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (final s in rows[r])
                  Expanded(
                    flex: (s.flex * 10).round(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: _keyFor(s, c),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _KeyCap extends StatefulWidget {
  final String label;
  final IconData? icon;
  final _Look look;
  final bool active;
  final String? tip;
  final String? alt;
  final HarvisColors colors;
  final VoidCallback onDown;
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

  @override
  void dispose() {
    _hideTip();
    super.dispose();
  }

  void _press() {
    setState(() => _down = true);
    widget.onDown();
    final tip = widget.tip;
    if (tip != null) _showTip(tip);
  }

  void _release() {
    _hideTip();
    if (mounted && _down) setState(() => _down = false);
    widget.onUp();
  }

  void _showTip(String text) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject();
    if (overlay == null || box is! RenderBox || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context).width;
    final cx = origin.dx + box.size.width / 2;
    final left = cx - 24 < 4 ? 4.0 : (cx - 24 > screen - 52 ? screen - 52.0 : cx - 24);
    final colors = widget.colors;
    _tip = OverlayEntry(
      builder: (_) => Positioned(
        left: left,
        top: origin.dy - 58,
        child: IgnorePointer(
          child: Container(
            width: 48,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              text,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: colors.onPrimary),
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

    Color bg;
    if (accent) {
      bg = c.primary;
    } else if (look == _Look.bar) {
      bg = Colors.transparent;
    } else if (look == _Look.fn || look == _Look.term) {
      bg = c.surface;
    } else {
      bg = c.surfaceHigh;
    }
    if (_down && !accent) bg = Color.alphaBlend(c.primary.withValues(alpha: 0.22), bg);

    final height = look == _Look.term ? 34.0 : (look == _Look.num || look == _Look.bar ? 38.0 : 44.0);
    final size = look == _Look.num
        ? 16.0
        : (look == _Look.fn || look == _Look.space)
            ? 13.0
            : look == _Look.term
                ? 12.0
                : look == _Look.emoji
                    ? 22.0
                    : 19.0;

    final face = widget.icon != null
        ? Icon(widget.icon, size: 21, color: fg)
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

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedScale(
        scale: _down ? 0.94 : 1,
        duration: const Duration(milliseconds: 90),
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
    );
  }
}
