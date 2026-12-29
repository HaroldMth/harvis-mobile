import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../protocol/companion.dart';
import '../state/controller.dart';
import 'builtin_keyboard.dart';
import 'virtual_desktop.dart';

class _Quality {
  final String label;
  final int width;
  final int quality;
  final int fps;
  const _Quality(this.label, this.width, this.quality, this.fps);
}

const _qualities = [
  _Quality('Data saver', 640, 40, 10),
  _Quality('Balanced', 960, 50, 15),
  _Quality('Sharp', 1280, 60, 15),
  _Quality('Max', 1920, 70, 20),
];

/// Live view of the desktop plus a touchpad and keyboard to control it.
///
/// Video: MJPEG from the companion (`/companion/desktop/stream`).
/// Input: batched events to `/companion/desktop/input` (type `batch`), applied
/// in order on the desktop through the KDE RemoteDesktop portal.
class RemoteDesktopPage extends StatefulWidget {
  const RemoteDesktopPage({super.key});

  @override
  State<RemoteDesktopPage> createState() => _RemoteDesktopPageState();
}

class _RemoteDesktopPageState extends State<RemoteDesktopPage> with WidgetsBindingObserver {
  HarvCompanionClient? _comp;

  // live view
  StreamSubscription<Uint8List>? _sub;
  ui.Image? _image;
  Uint8List? _pendingFrame;
  bool _decoding = false;
  bool _connecting = true;
  String? _streamError;
  int _failures = 0;
  int _generation = 0;
  Timer? _retryTimer;
  bool _inBackground = false;
  int _qualityIdx = 1;

  // input
  final List<Map<String, Object>> _queue = [];
  Timer? _flushTimer;
  bool _busy = false;
  String? _inputError;
  bool _direct = false;
  bool _holdLeft = false;
  bool _keyboard = false;
  double _sensitivity = 1.6;
  final Set<String> _mods = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startStream();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _retryTimer?.cancel();
    _flushTimer?.cancel();
    _sub?.cancel();
    // Send whatever is still queued (e.g. a button release) and never leave
    // the desktop with a stuck mouse button.
    final last = List<Map<String, Object>>.from(_queue);
    if (_holdLeft) last.add({'t': 'btn', 'b': 'left', 'd': 0});
    if (last.isNotEmpty) _comp?.inputBatch(last).catchError((Object _) {});
    _image?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_inBackground) {
        _inBackground = false;
        _failures = 0;
        _startStream();
      }
    } else if (state == AppLifecycleState.paused) {
      _inBackground = true;
      _generation++;
      _retryTimer?.cancel();
      _sub?.cancel();
      _sub = null;
      if (_holdLeft) {
        setState(() => _holdLeft = false);
        _enqueue({'t': 'btn', 'b': 'left', 'd': 0});
      }
    }
  }

  // ── live view ───────────────────────────────────────────────────────────
  void _startStream() {
    _retryTimer?.cancel();
    _sub?.cancel();
    final comp = AppScope.read(context).companion;
    _comp = comp;
    if (comp == null) {
      setState(() {
        _connecting = false;
        _streamError = 'Pair the desktop companion first (Desktop tab).';
      });
      return;
    }
    final gen = ++_generation;
    final q = _qualities[_qualityIdx];
    setState(() {
      _connecting = _image == null;
      _streamError = null;
    });
    _sub = comp.screenStream(width: q.width, quality: q.quality, fps: q.fps).listen(
      (frame) {
        if (gen != _generation) return;
        _failures = 0;
        _onFrame(frame);
      },
      onError: (Object e) {
        if (gen != _generation) return;
        _onStreamEnded('$e');
      },
      onDone: () {
        if (gen != _generation) return;
        _onStreamEnded('Live view closed by the desktop');
      },
      cancelOnError: true,
    );
  }

  void _onStreamEnded(String message) {
    if (!mounted || _inBackground) return;
    _failures++;
    setState(() {
      _connecting = false;
      _streamError = message;
    });
    if (_failures <= 4) {
      _retryTimer = Timer(Duration(seconds: 1 + _failures), () {
        if (mounted && !_inBackground) _startStream();
      });
    }
  }

  void _onFrame(Uint8List bytes) {
    _pendingFrame = bytes;
    if (!_decoding) _decodeLoop();
  }

  Future<ui.Image?> _decode(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  Future<void> _decodeLoop() async {
    _decoding = true;
    try {
      while (_pendingFrame != null && mounted) {
        final bytes = _pendingFrame!;
        _pendingFrame = null;
        final img = await _decode(bytes);
        if (img == null) continue;
        if (!mounted) {
          img.dispose();
          break;
        }
        final old = _image;
        setState(() {
          _image = img;
          _connecting = false;
          _streamError = null;
        });
        if (old != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        }
      }
    } finally {
      _decoding = false;
    }
  }

  // ── input ───────────────────────────────────────────────────────────────
  void _enqueue(Map<String, Object> event) {
    _queue.add(event);
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_busy || _flushTimer != null) return;
    _flushTimer = Timer(const Duration(milliseconds: 8), _flush);
  }

  Future<void> _flush() async {
    _flushTimer = null;
    if (_busy || _queue.isEmpty || !mounted) return;
    final comp = _comp;
    if (comp == null) {
      _queue.clear();
      return;
    }
    final batch = List<Map<String, Object>>.from(_queue);
    _queue.clear();
    _busy = true;
    try {
      await comp.inputBatch(batch);
      if (mounted && _inputError != null) setState(() => _inputError = null);
    } catch (e) {
      if (mounted && _inputError != '$e') setState(() => _inputError = '$e');
    } finally {
      _busy = false;
      if (_queue.isNotEmpty && mounted) _scheduleFlush();
    }
  }

  void _onMove(double dx, double dy) {
    if (_queue.isNotEmpty && _queue.last['t'] == 'mv') {
      final last = _queue.last;
      _queue[_queue.length - 1] = {
        't': 'mv',
        'dx': (last['dx'] as double) + dx,
        'dy': (last['dy'] as double) + dy,
      };
    } else {
      _queue.add({'t': 'mv', 'dx': dx, 'dy': dy});
    }
    _scheduleFlush();
  }

  void _onAbs(double fx, double fy) {
    if (_queue.isNotEmpty && _queue.last['t'] == 'abs') {
      _queue[_queue.length - 1] = {'t': 'abs', 'fx': fx, 'fy': fy};
    } else {
      _queue.add({'t': 'abs', 'fx': fx, 'fy': fy});
    }
    _scheduleFlush();
  }

  void _onScroll(double dx, double dy) {
    if (_queue.isNotEmpty && _queue.last['t'] == 'scr') {
      final last = _queue.last;
      _queue[_queue.length - 1] = {
        't': 'scr',
        'dx': (last['dx'] as double) + dx,
        'dy': (last['dy'] as double) + dy,
      };
    } else {
      _queue.add({'t': 'scr', 'dx': dx, 'dy': dy});
    }
    _scheduleFlush();
  }

  void _click(String button) {
    _queue.add({'t': 'btn', 'b': button, 'd': 1});
    _queue.add({'t': 'btn', 'b': button, 'd': 0});
    _scheduleFlush();
  }

  void _dragState(bool down) => _enqueue({'t': 'btn', 'b': 'left', 'd': down ? 1 : 0});

  void _toggleHold() {
    setState(() => _holdLeft = !_holdLeft);
    _enqueue({'t': 'btn', 'b': 'left', 'd': _holdLeft ? 1 : 0});
  }

  // ── keyboard ────────────────────────────────────────────────────────────
  static const _modOrder = ['ctrl', 'alt', 'shift', 'super'];

  String _combo(String key) {
    final mods = _modOrder.where(_mods.contains).toList();
    return [...mods, key].join('+');
  }

  void _sendNamed(String name) {
    _enqueue({'t': 'combo', 'k': _combo(name)});
    if (_mods.isNotEmpty) setState(_mods.clear);
  }

  void _onKeyboardChar(String s) {
    const named = {
      '\x1b[A': 'up',
      '\x1b[B': 'down',
      '\x1b[C': 'right',
      '\x1b[D': 'left',
      '\x1b': 'esc',
      '\t': 'tab',
      '\r': 'enter',
      '\n': 'enter',
    };
    final name = named[s];
    if (name != null) {
      _sendNamed(name);
      return;
    }
    if (s == '\x1f') {
      // the keyboard's readline-style undo key
      _enqueue({'t': 'combo', 'k': 'ctrl+z'});
      return;
    }
    if (s.isEmpty || s.codeUnitAt(0) < 0x20) return;
    if (_mods.isNotEmpty && s.runes.length == 1) {
      _sendNamed(s.toLowerCase());
      return;
    }
    _enqueue({'t': 'txt', 's': s});
  }

  void _toggleMod(String mod) {
    setState(() {
      if (!_mods.add(mod)) _mods.remove(mod);
    });
  }

  // ── UI ──────────────────────────────────────────────────────────────────
  Future<void> _tuneDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Pointer speed'),
          content: Slider(
            min: 0.6,
            max: 3.5,
            divisions: 29,
            value: _sensitivity,
            label: _sensitivity.toStringAsFixed(1),
            onChanged: (v) {
              setLocal(() {});
              setState(() => _sensitivity = v);
            },
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(
          'Remote control',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text),
        ),
        actions: [
          IconButton(
            tooltip: 'Virtual desktop',
            icon: const Icon(Icons.desktop_windows_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const VirtualDesktopPage())),
          ),
          PopupMenuButton<int>(
            tooltip: 'Video quality',
            icon: const Icon(Icons.high_quality_outlined),
            initialValue: _qualityIdx,
            onSelected: (i) {
              setState(() => _qualityIdx = i);
              _failures = 0;
              _startStream();
            },
            itemBuilder: (_) => [
              for (var i = 0; i < _qualities.length; i++)
                PopupMenuItem<int>(
                  value: i,
                  child: Text('${_qualities[i].label} (${_qualities[i].width}px)'),
                ),
            ],
          ),
          IconButton(
            tooltip: 'Pointer speed',
            icon: const Icon(Icons.speed_rounded),
            onPressed: _tuneDialog,
          ),
          IconButton(
            tooltip: 'Reconnect',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              _failures = 0;
              _startStream();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(flex: 3, child: _buildVideo(colors)),
            if (_inputError != null) _buildInputError(colors),
            _buildToolbar(colors),
            if (_keyboard) ...[
              _buildModifierRow(colors),
              BuiltinKeyboard(
                onHide: () => setState(() => _keyboard = false),
                onRawChar: _onKeyboardChar,
                onRawBackspace: () => _sendNamed('backspace'),
                onRawEnter: () => _sendNamed('enter'),
              ),
            ] else
              Expanded(flex: 2, child: _buildTouchpad(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildVideo(HarvisColors colors) {
    final img = _image;
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (img != null)
            Center(
              child: AspectRatio(
                aspectRatio: img.width / img.height,
                child: _direct
                    ? _Pad(
                        direct: true,
                        sensitivity: _sensitivity,
                        onMove: _onMove,
                        onAbs: _onAbs,
                        onClick: _click,
                        onDrag: _dragState,
                        onScroll: _onScroll,
                        child: RawImage(image: img, fit: BoxFit.fill),
                      )
                    : RawImage(image: img, fit: BoxFit.fill),
              ),
            ),
          if (_connecting && img == null)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Connecting to the desktop…\nIf KDE asks to share the screen, approve it on the PC.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          if (_streamError != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _streamError!,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.danger, fontSize: 12.5),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        _failures = 0;
                        _startStream();
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInputError(HarvisColors colors) {
    return GestureDetector(
      onTap: () => setState(() => _inputError = null),
      child: Container(
        width: double.infinity,
        color: colors.dangerSoft,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          'Input failed: $_inputError',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.danger, fontSize: 12),
        ),
      ),
    );
  }

  Widget _buildToolbar(HarvisColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(
        children: [
          _ToolButton(icon: Icons.mouse_outlined, label: 'Left', onTap: () => _click('left')),
          _ToolButton(icon: Icons.adjust_rounded, label: 'Middle', onTap: () => _click('middle')),
          _ToolButton(icon: Icons.mouse_rounded, label: 'Right', onTap: () => _click('right')),
          _ToolButton(
            icon: Icons.pan_tool_alt_outlined,
            label: 'Hold',
            active: _holdLeft,
            onTap: _toggleHold,
          ),
          _ToolButton(
            icon: _direct ? Icons.touch_app_rounded : Icons.touch_app_outlined,
            label: _direct ? 'Direct' : 'Pad',
            active: _direct,
            onTap: () => setState(() => _direct = !_direct),
          ),
          _ToolButton(
            icon: Icons.keyboard_alt_outlined,
            label: 'Keys',
            active: _keyboard,
            onTap: () => setState(() => _keyboard = !_keyboard),
          ),
        ],
      ),
    );
  }

  Widget _buildModifierRow(HarvisColors colors) {
    Widget mod(String id, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: FilterChip(
            label: Text(label),
            selected: _mods.contains(id),
            onSelected: (_) => _toggleMod(id),
          ),
        );
    Widget key(String name, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ActionChip(label: Text(label), onPressed: () => _sendNamed(name)),
        );
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          mod('ctrl', 'Ctrl'),
          mod('alt', 'Alt'),
          mod('shift', 'Shift'),
          mod('super', 'Super'),
          key('delete', 'Del'),
          key('home', 'Home'),
          key('end', 'End'),
          key('pageup', 'PgUp'),
          key('pagedown', 'PgDn'),
          key('f5', 'F5'),
          key('f11', 'F11'),
        ],
      ),
    );
  }

  Widget _buildTouchpad(HarvisColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surfaceRaised,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: _Pad(
            direct: false,
            sensitivity: _sensitivity,
            onMove: _onMove,
            onAbs: _onAbs,
            onClick: _click,
            onDrag: _dragState,
            onScroll: _onScroll,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _direct
                      ? 'Direct mode: touch the screen above.\nTap = click · 2-finger drag = scroll'
                      : 'Touchpad\nDrag = move · Tap = click · 2-finger tap = right click\n'
                          '2-finger drag = scroll · Double-tap + drag = drag',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textFaint, fontSize: 12.5, height: 1.5),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  const _ToolButton({required this.icon, required this.label, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: active ? colors.primarySoft : colors.surfaceRaised,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: active ? colors.primary : colors.text),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(fontSize: 10.5, color: active ? colors.primary : colors.textMuted),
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

/// Multi-touch gesture surface.
///
/// Relative mode (touchpad): drag moves the pointer, tap clicks, two-finger tap
/// right-clicks, two-finger drag scrolls, double-tap then drag holds the left
/// button. Direct mode: the pointer follows the finger over the live view.
class _Pad extends StatefulWidget {
  final bool direct;
  final double sensitivity;
  final void Function(double dx, double dy) onMove;
  final void Function(double fx, double fy) onAbs;
  final void Function(String button) onClick;
  final void Function(bool down) onDrag;
  final void Function(double dx, double dy) onScroll;
  final Widget child;

  const _Pad({
    required this.direct,
    required this.sensitivity,
    required this.onMove,
    required this.onAbs,
    required this.onClick,
    required this.onDrag,
    required this.onScroll,
    required this.child,
  });

  @override
  State<_Pad> createState() => _PadState();
}

class _PadState extends State<_Pad> {
  static const double _tapSlop = 10;
  static const int _tapMs = 300;
  static const int _doubleTapMs = 350;

  final Stopwatch _clock = Stopwatch()..start();
  final Map<int, Offset> _pos = {};
  final Map<int, Offset> _start = {};
  int _gestureStart = 0;
  int _maxPointers = 0;
  bool _moved = false;
  bool _multi = false;
  int _lastTapUp = -100000;
  bool _dragCandidate = false;
  bool _dragging = false;

  double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  void _abs(Offset local) {
    final box = context.findRenderObject();
    if (box is! RenderBox || box.size.isEmpty) return;
    widget.onAbs(_unit(local.dx / box.size.width), _unit(local.dy / box.size.height));
  }

  void _down(PointerDownEvent e) {
    final now = _clock.elapsedMilliseconds;
    if (_pos.isEmpty) {
      _gestureStart = now;
      _maxPointers = 0;
      _moved = false;
      _multi = false;
      _dragCandidate = !widget.direct && now - _lastTapUp < _doubleTapMs;
    }
    _pos[e.pointer] = e.localPosition;
    _start[e.pointer] = e.localPosition;
    if (_pos.length > _maxPointers) _maxPointers = _pos.length;
    if (_pos.length > 1) _multi = true;
    if (widget.direct && _pos.length == 1) _abs(e.localPosition);
  }

  void _move(PointerMoveEvent e) {
    final prev = _pos[e.pointer];
    if (prev == null) return;
    final cur = e.localPosition;
    _pos[e.pointer] = cur;
    final delta = cur - prev;
    final startPt = _start[e.pointer] ?? cur;
    if ((cur - startPt).distance > _tapSlop) _moved = true;

    if (_pos.length >= 2) {
      final n = _pos.length;
      // natural scrolling: content follows the fingers (120 units = one wheel notch)
      widget.onScroll(-delta.dx * 3.0 / n, -delta.dy * 3.0 / n);
      return;
    }
    if (_multi) return; // one finger of a multi-touch gesture lifted; wait for all up
    if (widget.direct) {
      _abs(cur);
      return;
    }
    if (_dragCandidate && !_dragging && (cur - startPt).distance > 4) {
      _dragging = true;
      widget.onDrag(true);
    }
    final speed = delta.distance;
    final gain = widget.sensitivity * (1.0 + (speed / 18.0).clamp(0.0, 2.0));
    widget.onMove(delta.dx * gain, delta.dy * gain);
  }

  void _up(PointerEvent e) {
    if (!_pos.containsKey(e.pointer)) return;
    _pos.remove(e.pointer);
    _start.remove(e.pointer);
    if (_pos.isNotEmpty) return;
    final now = _clock.elapsedMilliseconds;
    final isTap = e is PointerUpEvent && !_moved && now - _gestureStart < _tapMs;
    if (_dragging) {
      _dragging = false;
      widget.onDrag(false);
    } else if (isTap) {
      if (_maxPointers == 1) {
        widget.onClick('left');
        _lastTapUp = now;
      } else if (_maxPointers == 2) {
        widget.onClick('right');
      } else if (_maxPointers >= 3) {
        widget.onClick('middle');
      }
    }
    _maxPointers = 0;
    _multi = false;
  }

  @override
  void dispose() {
    if (_dragging) widget.onDrag(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: widget.child,
    );
  }
}
