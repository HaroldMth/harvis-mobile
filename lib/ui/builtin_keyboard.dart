import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/theme.dart';

/// Fast built-in in-app keyboard modeled after the reference `#kb` deck.
///
/// Works seamlessly across all 5 HARVIS themes and text scales, either mutating a
/// [TextEditingController] directly or emitting raw key events for terminal PTYs.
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

class _BuiltinKeyboardState extends State<BuiltinKeyboard> {
  bool _shift = false;
  bool _symbols = false;
  Timer? _repeatDelay;
  Timer? _repeatTick;

  static const _alphaRows = [
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
  ];

  static const _symbolRows = [
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['@', '#', '\$', '%', '&', '-', '+', '(', ')', '/'],
    ['*', '"', "'", ':', ';', '!', '?', '~', '`'],
    ['=', '{', '}', '[', ']', '<', '>', '\\', '|', '^'],
  ];

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  void _stopRepeat() {
    _repeatDelay?.cancel();
    _repeatTick?.cancel();
    _repeatDelay = null;
    _repeatTick = null;
  }

  void _insertText(String text) {
    if (widget.onRawChar != null && widget.controller == null) {
      widget.onRawChar!(text);
      return;
    }
    final c = widget.controller;
    if (c == null) {
      widget.onRawChar?.call(text);
      return;
    }
    final sel = c.selection;
    final current = c.text;
    final start = sel.isValid ? sel.start.clamp(0, current.length) : current.length;
    final end = sel.isValid ? sel.end.clamp(0, current.length) : current.length;
    final next = current.replaceRange(start, end, text);
    final cursor = start + text.length;
    c.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: cursor));
  }

  void _backspace() {
    if (widget.onRawBackspace != null && widget.controller == null) {
      widget.onRawBackspace!();
      return;
    }
    final c = widget.controller;
    if (c == null) {
      widget.onRawBackspace?.call();
      return;
    }
    final current = c.text;
    if (current.isEmpty) return;
    final sel = c.selection;
    final start = sel.isValid ? sel.start.clamp(0, current.length) : current.length;
    final end = sel.isValid ? sel.end.clamp(0, current.length) : current.length;
    if (start != end) {
      final next = current.replaceRange(start, end, '');
      c.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: start));
      return;
    }
    if (start <= 0) return;
    final next = current.replaceRange(start - 1, start, '');
    c.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: start - 1));
  }

  void _press(String key) {
    HapticFeedback.selectionClick();
    if (key == '⌫') {
      _backspace();
      return;
    }
    if (key == '⇧') {
      setState(() => _shift = !_shift);
      return;
    }
    if (key == '?123' || key == 'abc') {
      setState(() => _symbols = !_symbols);
      return;
    }
    if (key == '▾') {
      widget.onHide?.call();
      return;
    }
    if (key == '↵') {
      if (widget.onRawEnter != null && widget.controller == null) {
        widget.onRawEnter!();
      } else if (widget.onEnter != null) {
        widget.onEnter!();
      } else {
        _insertText('\n');
      }
      return;
    }
    final out = key == 'space' ? ' ' : key;
    _insertText(out);
    if (_shift && !_symbols) {
      setState(() => _shift = false);
    }
  }

  void _startBackspaceHold() {
    _stopRepeat();
    _press('⌫');
    _repeatDelay = Timer(const Duration(milliseconds: 380), () {
      _repeatTick = Timer.periodic(const Duration(milliseconds: 55), (_) {
        if (mounted) {
          _backspace();
        } else {
          _stopRepeat();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final baseRows = _symbols
        ? _symbolRows
        : _alphaRows.map((r) => r.map((k) => _shift ? k.toUpperCase() : k).toList()).toList();
    final rows = <List<String>>[
      baseRows[0],
      baseRows[1],
      if (_symbols) ...[
        [...baseRows[2], '⌫'],
        baseRows[3],
      ] else
        ['⇧', ...baseRows[2], '⌫'],
      [_symbols ? 'abc' : '?123', ',', 'space', '.', '▾', '↵'],
    ];

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border(top: BorderSide(color: c.border, width: 0.8)),
      ),
      padding: EdgeInsets.fromLTRB(4, 8, 4, 8 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              children: [
                if (r == 1 && rows[r].length == 9) const SizedBox(width: 14),
                for (final key in rows[r]) ...[
                  Expanded(
                    flex: key == 'space'
                        ? 50
                        : (key == '⇧' || key == '⌫' || key == '?123' || key == 'abc' || key == '↵' || key == '▾')
                            ? 15
                            : 10,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: _KeyCap(
                        label: key,
                        highlighted: (key == '⇧' && _shift) || key == '↵',
                        accent: key == '↵',
                        // Fire on pointer-down: no waiting for a completed tap, so
                        // fast or slightly-moving taps are not dropped.
                        onPress: key == '⌫' ? _startBackspaceHold : () => _press(key),
                        onRelease: key == '⌫' ? _stopRepeat : null,
                        colors: c,
                      ),
                    ),
                  ),
                ],
                if (r == 1 && rows[r].length == 9) const SizedBox(width: 14),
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
  final bool highlighted;
  final bool accent;
  final VoidCallback onPress;
  final VoidCallback? onRelease;
  final HarvisColors colors;

  const _KeyCap({
    required this.label,
    required this.highlighted,
    required this.accent,
    required this.onPress,
    required this.onRelease,
    required this.colors,
  });

  @override
  State<_KeyCap> createState() => _KeyCapState();
}

class _KeyCapState extends State<_KeyCap> {
  bool _down = false;

  void _setDown(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final label = widget.label;
    final accent = widget.accent;
    final isSpecial = label.length > 1 || '⇧⌫▾↵'.contains(label);
    final base = accent
        ? colors.primary
        : widget.highlighted
            ? colors.primary.withValues(alpha: 0.25)
            : isSpecial
                ? colors.surfaceHigh
                : colors.surface;
    final bg = _down && !accent ? colors.primary.withValues(alpha: 0.18) : base;
    final fg = accent ? colors.onPrimary : colors.text;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        _setDown(true);
        widget.onPress();
      },
      onPointerUp: (_) {
        _setDown(false);
        widget.onRelease?.call();
      },
      onPointerCancel: (_) {
        _setDown(false);
        widget.onRelease?.call();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        height: 44,
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(_down ? 0.96 : 1, _down ? 0.96 : 1, 1),
        transformAlignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: accent ? colors.primary : colors.border, width: 0.7),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: label == 'space'
                ? 12.5
                : label.length > 1
                    ? 13.5
                    : 18,
            fontWeight: accent ? FontWeight.w700 : FontWeight.w500,
            color: fg,
          ),
        ),
      ),
    );
  }
}
