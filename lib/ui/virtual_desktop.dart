import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../protocol/attachments.dart';
import '../protocol/companion.dart';
import '../state/controller.dart';

/// A separate, isolated browser desktop. It streams in **Watch Only**
/// (`read_only`) by default; **Take Control** switches to `interactive` so the
/// phone can click and type without touching Harold's live screen.
class VirtualDesktopPage extends StatefulWidget {
  const VirtualDesktopPage({super.key});

  @override
  State<VirtualDesktopPage> createState() => _VirtualDesktopPageState();
}

class _VirtualDesktopPageState extends State<VirtualDesktopPage> with WidgetsBindingObserver {
  HarvCompanionClient? _comp;
  VDeskStatus _status = const VDeskStatus();
  StreamSubscription<Uint8List>? _sub;
  ui.Image? _image;
  Uint8List? _pending;
  bool _decoding = false;
  bool _connecting = true;
  String? _error;
  final _url = TextEditingController();
  final _text = TextEditingController();
  bool _inBackground = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _image?.dispose();
    _url.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _inBackground = true;
      _sub?.cancel();
      _sub = null;
    } else if (state == AppLifecycleState.resumed && _inBackground) {
      _inBackground = false;
      _startStream();
    }
  }

  Future<void> _boot() async {
    final c = AppScope.read(context).companion;
    _comp = c;
    if (c == null) {
      setState(() {
        _connecting = false;
        _error = 'Pair the desktop companion first.';
      });
      return;
    }
    try {
      final s = await c.vdeskStatus();
      if (mounted) setState(() => _status = s);
    } catch (_) {}
    _startStream();
  }

  void _startStream() {
    final c = _comp;
    if (c == null) return;
    _sub?.cancel();
    setState(() {
      _connecting = _image == null;
      _error = null;
    });
    _sub = c.vdeskStream(quality: 55, fps: 8).listen(
      _onFrame,
      onError: (Object e) {
        if (mounted) {
          setState(() {
            _connecting = false;
            _error = '$e';
          });
        }
      },
      onDone: () {
        if (mounted) setState(() => _connecting = false);
      },
    );
  }

  Future<void> _onFrame(Uint8List bytes) async {
    if (_decoding) {
      _pending = bytes;
      return;
    }
    _decoding = true;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = frame.image;
        _connecting = false;
      });
    } catch (_) {
    } finally {
      _decoding = false;
      final next = _pending;
      _pending = null;
      if (next != null) _onFrame(next);
    }
  }

  Future<void> _setMode(String mode) async {
    final c = _comp;
    if (c == null) return;
    try {
      await c.vdeskSetMode(mode);
      final s = await c.vdeskStatus();
      if (mounted) setState(() => _status = s);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _tap(Offset local, Size box) async {
    if (_status.readOnly) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Watch Only: press Take Control to click')));
      return;
    }
    final c = _comp;
    if (c == null) return;
    final fx = (local.dx / box.width).clamp(0.0, 1.0);
    final fy = (local.dy / box.height).clamp(0.0, 1.0);
    try {
      await c.vdeskInput([
        {'t': 'abs', 'fx': fx, 'fy': fy},
        {'t': 'btn', 'b': 'left', 'd': 1},
        {'t': 'btn', 'b': 'left', 'd': 0},
      ]);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final readOnly = _status.readOnly;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text('Virtual desktop', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text)),
        actions: [
          IconButton(tooltip: 'Reconnect', icon: const Icon(Icons.refresh_rounded), onPressed: _startStream),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Chip(
                    avatar: Icon(readOnly ? Icons.visibility_outlined : Icons.touch_app_outlined, size: 16),
                    label: Text(readOnly ? 'Watch Only' : 'Take Control'),
                  ),
                  const Spacer(),
                  if (readOnly)
                    FilledButton(onPressed: () => _setMode('interactive'), child: const Text('Take Control'))
                  else
                    OutlinedButton(onPressed: () => _setMode('read_only'), child: const Text('Back to Watch Only')),
                ],
              ),
            ),
            Expanded(
              child: GestureDetector(
                onTapUp: (d) {
                  final box = context.size ?? const Size(1, 1);
                  _tap(d.localPosition, Size(box.width, box.height));
                },
                child: Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: _image != null
                      ? RawImage(image: _image, fit: BoxFit.contain)
                      : _connecting
                          ? const CircularProgressIndicator()
                          : Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(_error ?? 'No frames yet. The desktop starts on first connect.', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted)),
                            ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: TextField(controller: _url, decoration: const InputDecoration(hintText: 'https://…', isDense: true))),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: () async {
                          final c = _comp;
                          if (c == null || _url.text.trim().isEmpty) return;
                          try {
                            await c.vdeskOpen(_url.text.trim());
                            _startStream();
                          } catch (e) {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                          }
                        },
                        child: const Text('Open'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: _text, decoration: InputDecoration(hintText: readOnly ? 'Take Control to type' : 'Type into the desktop…', isDense: true))),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        onPressed: readOnly
                            ? null
                            : () async {
                                final c = _comp;
                                if (c == null || _text.text.isEmpty) return;
                                await c.vdeskInput([{'t': 'txt', 's': _text.text}]);
                                _text.clear();
                              },
                        icon: const Icon(Icons.keyboard),
                      ),
                      IconButton.filledTonal(
                        onPressed: readOnly ? null : () async => _comp?.vdeskInput([{'t': 'key', 'k': 'Enter'}]),
                        icon: const Icon(Icons.keyboard_return),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
