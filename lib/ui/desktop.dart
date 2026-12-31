import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../protocol/companion.dart';
import '../state/controller.dart';
import 'remote.dart';
import 'widgets.dart';

/// HARVIS desktop companion: live screenshot with remote click input, media
/// and brightness sliders, stats, daemons and logs.
class DesktopPage extends StatefulWidget {
  const DesktopPage({super.key});
  @override
  State<DesktopPage> createState() => _DesktopPageState();
}

class _DesktopPageState extends State<DesktopPage> {
  CompanionStats? _stats;
  CompanionMedia? _media;
  List<CompanionDaemon> _daemons = [];
  Uint8List? _screenshot;
  int _shotW = 0;
  int _shotH = 0;
  String? _error;
  bool _loading = true;
  bool _busyShot = false;
  bool _tapToClick = true;
  double _volume = 50;
  double _brightness = 50;
  bool _sliderTouched = false;
  Timer? _timer;
  final TransformationController _transform = TransformationController();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted &&
          TickerMode.getValuesNotifier(context).value.enabled &&
          AppScope.read(context).hasCompanion &&
          !_sliderTouched)
        _refresh(silent: true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _transform.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    final c = AppScope.read(context);
    final comp = c.companion;
    if (comp == null) {
      setState(() => _loading = false);
      return;
    }
    if (!silent) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        comp.stats(),
        comp.media(),
        comp.daemons(),
      ]);
      if (!mounted) return;
      setState(() {
        _stats = results[0] as CompanionStats;
        _media = results[1] as CompanionMedia;
        _daemons = results[2] as List<CompanionDaemon>;
        if (!_sliderTouched) {
          _volume = _media!.volume.clamp(0, 100).toDouble();
          _brightness = _media!.brightness.clamp(0, 100).toDouble();
        }
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _refreshScreenshot() async {
    final comp = AppScope.read(context).companion;
    if (comp == null || _busyShot) return;
    setState(() => _busyShot = true);
    try {
      final bytes = await comp.screenshot();
      if (!mounted) return;
      final data = Uint8List.fromList(bytes);
      try {
        final codec = await ui.instantiateImageCodec(data);
        final frame = await codec.getNextFrame();
        _shotW = frame.image.width;
        _shotH = frame.image.height;
        frame.image.dispose();
        codec.dispose();
      } catch (_) {}
      setState(() {
        _screenshot = data;
        _busyShot = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyShot = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Screenshot failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _sendInput(Map<String, dynamic> action, String label) async {
    final comp = AppScope.read(context).companion;
    if (comp == null) return;
    try {
      await comp.input(action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(label),
            duration: const Duration(milliseconds: 900),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Input failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _mediaAction(String action) async {
    final comp = AppScope.read(context).companion;
    if (comp == null) return;
    try {
      await comp.mediaAction(action);
      await _refresh(silent: true);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Media action failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _setVolume(int v) async {
    final comp = AppScope.read(context).companion;
    if (comp == null) return;
    try {
      await comp.setVolume(v);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Volume failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _setBrightness(int v) async {
    final comp = AppScope.read(context).companion;
    if (comp == null) return;
    try {
      await comp.setBrightness(v);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Brightness failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  void _onScreenshotTap(TapUpDetails details, BoxConstraints box) {
    if (!_tapToClick || _screenshot == null || _shotW <= 0 || _shotH <= 0)
      return;
    // The tap is hit-tested inside InteractiveViewer's child, so localPosition
    // is already in the child's (untransformed) space: no toScene needed.
    final pos = details.localPosition;
    // Image is laid out with BoxFit.contain inside the viewer box.
    final scale = (box.maxWidth / _shotW) < (box.maxHeight / _shotH)
        ? box.maxWidth / _shotW
        : box.maxHeight / _shotH;
    final drawW = _shotW * scale;
    final drawH = _shotH * scale;
    final offX = (box.maxWidth - drawW) / 2;
    final offY = (box.maxHeight - drawH) / 2;
    final ix = ((pos.dx - offX) / scale).round();
    final iy = ((pos.dy - offY) / scale).round();
    if (ix < 0 || iy < 0 || ix > _shotW || iy > _shotH) return;
    _sendInput({'type': 'click', 'x': ix, 'y': iy}, 'Clicked at $ix,$iy');
  }

  Future<void> _remoteInputSheet() async {
    await showAppSheet<void>(
      context,
      builder: (_) => _RemoteInputSheet(onSendInput: _sendInput),
    );
  }

  Future<void> _daemonLogsSheet(CompanionDaemon d) async {
    final comp = AppScope.read(context).companion;
    final colors = context.colors;
    if (comp == null) return;
    String logs = 'Loading logs…';
    try {
      logs = await comp.daemonLogs(d.unit, lines: 180);
    } catch (e) {
      logs = 'Could not load logs: $e';
    }
    if (!mounted) return;
    await showAppSheet<void>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(
            d.unit,
            subtitle: d.description.isEmpty
                ? '${d.active} · ${d.sub}'
                : d.description,
            trailing: IconButton(
              tooltip: 'Restart/stop unit',
              icon: Icon(
                Icons.power_settings_new_rounded,
                color: colors.danger,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                final ok = await confirmDialog(
                  context,
                  title: 'Stop ${d.unit}?',
                  message: 'This kills the service process on the desktop. HARVIS tools that depend on it stop until it is started again.',
                  confirm: 'Stop unit',
                  destructive: true,
                );
                if (ok == true) {
                  try {
                    await comp.killDaemon(d.unit);
                    if (mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Stop signal sent to ${d.unit}'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                  } catch (e) {
                    if (mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Failed: $e'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                  }
                  _refresh(silent: true);
                }
              },
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Panel(
                color: colors.codeBackground,
                child: SelectableText(
                  logs,
                  style: monoStyle(
                    context,
                    size: 11,
                    height: 1.4,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    if (!c.hasCompanion) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.background,
          title: Text(
            'Desktop',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.text,
            ),
          ),
        ),
        body: _CompanionPairingCard(
          initialUrl: c.suggestedCompanionUrl,
          onPaired: () => _refresh(),
        ),
      );
    }
    final s = _stats;
    final m = _media;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(
          'Desktop',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: colors.text,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Remote control (live view)',
            icon: const Icon(Icons.cast_connected_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RemoteDesktopPage()),
            ),
          ),
          IconButton(
            tooltip: 'Remote input',
            icon: const Icon(Icons.keyboard_alt_outlined),
            onPressed: _remoteInputSheet,
          ),
          IconButton(
            tooltip: 'Refresh all',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              _refresh();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
          children: [
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: colors.danger,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Companion error: $_error',
                            style: TextStyle(fontSize: 12.5, color: colors.text),
                          ),
                        ),
                        TextButton(onPressed: _refresh, child: const Text('Retry')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const PairingPromptNotice(
                      message: 'Token rejected or missing? Re-pair the desktop companion.',
                      prompt: 'Give me a fresh HARVIS Mobile pairing QR code and companion code.',
                    ),
                  ],
                ),
              ),
            if (_loading && s == null)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (s != null) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.computer_rounded,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.hostname.isEmpty ? 'Desktop' : s.hostname,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: colors.text,
                            ),
                          ),
                        ),
                        Pill(
                          label:
                              'up ${s.uptimeHours.toStringAsFixed(1)}h · load ${s.load1.toStringAsFixed(2)}',
                          color: colors.textMuted,
                          icon: Icons.schedule_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _Gauge(
                            label: 'CPU',
                            value: s.cpuPercent,
                            fraction: s.cpuPercent / 100,
                            detail: '${s.cpuPercent.toStringAsFixed(0)}%',
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Gauge(
                            label: 'RAM',
                            value: s.ramUsedMb,
                            fraction: s.ramTotalMb > 0
                                ? s.ramUsedMb / s.ramTotalMb
                                : 0,
                            detail:
                                '${(s.ramUsedMb / 1024).toStringAsFixed(1)} / ${(s.ramTotalMb / 1024).toStringAsFixed(1)} GB',
                            color: colors.success,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _Gauge(
                            label: 'Disk',
                            value: s.diskUsedGb,
                            fraction: s.diskTotalGb > 0
                                ? s.diskUsedGb / s.diskTotalGb
                                : 0,
                            detail:
                                '${s.diskUsedGb.toStringAsFixed(0)} / ${s.diskTotalGb.toStringAsFixed(0)} GB',
                            color: colors.warning,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _Gauge(
                            label: 'Battery',
                            value: s.batteryPercent.toDouble(),
                            fraction: s.batteryPercent / 100,
                            detail:
                                '${s.batteryPercent}%${s.batteryCharging ? ' charging' : ''}',
                            color: s.batteryPercent < 20 && !s.batteryCharging
                                ? colors.danger
                                : colors.secondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (m != null) ...[
              const SectionTitle('Media & display'),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.music_note_rounded,
                          size: 16,
                          color: colors.secondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            m.title.isEmpty
                                ? '${m.player.isEmpty ? 'No player' : m.player} · ${m.status}'
                                : '${m.title}${m.player.isEmpty ? '' : ' · ${m.player}'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous',
                          icon: const Icon(Icons.skip_previous_rounded),
                          onPressed: () => _mediaAction('previous'),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Play / pause',
                          icon: Icon(
                            m.status == 'Playing'
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          onPressed: () => _mediaAction('play_pause'),
                        ),
                        IconButton(
                          tooltip: 'Next',
                          icon: const Icon(Icons.skip_next_rounded),
                          onPressed: () => _mediaAction('next'),
                        ),
                        IconButton(
                          tooltip: 'Volume down',
                          icon: const Icon(Icons.volume_down_rounded),
                          onPressed: () {
                            setState(
                              () => _volume = (_volume - 5).clamp(0, 100),
                            );
                            _setVolume(_volume.round());
                          },
                        ),
                        IconButton(
                          tooltip: 'Volume up',
                          icon: const Icon(Icons.volume_up_rounded),
                          onPressed: () {
                            setState(
                              () => _volume = (_volume + 5).clamp(0, 100),
                            );
                            _setVolume(_volume.round());
                          },
                        ),
                        IconButton(
                          tooltip: m.muted ? 'Unmute' : 'Mute',
                          icon: Icon(
                            m.muted
                                ? Icons.volume_off_rounded
                                : Icons.volume_mute_rounded,
                          ),
                          onPressed: () => _mediaAction('mute'),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.volume_up_rounded,
                          size: 16,
                          color: colors.textMuted,
                        ),
                        Expanded(
                          child: Slider(
                            value: _volume.clamp(0, 100),
                            min: 0,
                            max: 100,
                            divisions: 20,
                            label: '${_volume.round()}%',
                            onChangeStart: (_) => _sliderTouched = true,
                            onChanged: (v) => setState(() => _volume = v),
                            onChangeEnd: (v) {
                              _sliderTouched = false;
                              _setVolume(v.round());
                            },
                          ),
                        ),
                        SizedBox(
                          width: 36,
                          child: Text(
                            '${_volume.round()}%',
                            textAlign: TextAlign.right,
                            style: monoStyle(
                              context,
                              size: 11.5,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.brightness_6_rounded,
                          size: 16,
                          color: colors.textMuted,
                        ),
                        Expanded(
                          child: Slider(
                            value: _brightness.clamp(0, 100),
                            min: 0,
                            max: 100,
                            divisions: 20,
                            label: '${_brightness.round()}%',
                            onChangeStart: (_) => _sliderTouched = true,
                            onChanged: (v) => setState(() => _brightness = v),
                            onChangeEnd: (v) {
                              _sliderTouched = false;
                              _setBrightness(v.round());
                            },
                          ),
                        ),
                        SizedBox(
                          width: 36,
                          child: Text(
                            '${_brightness.round()}%',
                            textAlign: TextAlign.right,
                            style: monoStyle(
                              context,
                              size: 11.5,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SectionTitle('Screenshot'),
            Panel(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _screenshot == null
                        ? 'No screenshot yet'
                        : 'Tap to click · pinch to zoom${_shotW > 0 ? ' · $_shotW×$_shotH' : ''}',
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _tapToClick = !_tapToClick),
                        icon: Icon(
                          _tapToClick
                              ? Icons.touch_app_rounded
                              : Icons.pan_tool_alt_outlined,
                          size: 15,
                        ),
                        label: Text(
                          _tapToClick ? 'Tap-to-click on' : 'Tap-to-click off',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Reset zoom',
                        icon: const Icon(Icons.fit_screen_rounded, size: 19),
                        onPressed: () {
                          _transform.value = Matrix4.identity();
                        },
                      ),
                      IconButton(
                        tooltip: 'Send arrow keys',
                        icon: const Icon(Icons.open_with_rounded, size: 19),
                        onPressed: () async {
                          final colors2 = colors;
                          await showAppSheet<void>(
                            context,
                            builder: (ctx) => Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SheetHeader(
                                    'Remote arrows',
                                    subtitle: 'Move the pointer relative to its current position',
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      for (final k in const [
                                        ('←', -30, 0),
                                        ('↑', 0, -30),
                                        ('↓', 0, 30),
                                        ('→', 30, 0),
                                      ])
                                        Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: OutlinedButton(
                                            onPressed: () => _sendInput({
                                              'type': 'move',
                                              'dx': k.$2,
                                              'dy': k.$3,
                                            }, 'Pointer moved'),
                                            child: Text(
                                              k.$1,
                                              style: TextStyle(
                                                fontSize: 16,
                                                color: colors2.text,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _busyShot ? null : _refreshScreenshot,
                        icon: _busyShot
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.photo_camera_outlined, size: 16),
                        label: const Text(
                          'Capture',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_screenshot == null)
                    Container(
                      height: 190,
                      decoration: BoxDecoration(
                        color: colors.codeBackground,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.border),
                      ),
                      child: Center(
                        child: Text(
                          'Press Capture to fetch the desktop screen',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: 250,
                      child: LayoutBuilder(
                        builder: (ctx, box) => ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            color: Colors.black,
                            child: InteractiveViewer(
                              transformationController: _transform,
                              minScale: 0.5,
                              maxScale: 5,
                              child: GestureDetector(
                                onTapUp: (d) => _onScreenshotTap(d, box),
                                child: SizedBox(
                                  width: box.maxWidth,
                                  height: box.maxHeight,
                                  child: Image.memory(
                                    _screenshot!,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SectionTitle('Daemons & services'),
            if (_daemons.isEmpty)
              Panel(
                child: Text(
                  'No daemons reported. The companion lists harvis-related systemd units.',
                  style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                ),
              )
            else
              for (final d in _daemons)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Panel(
                    padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                    onTap: () => _daemonLogsSheet(d),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: d.isActive
                                ? colors.success
                                : colors.textFaint,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.unit,
                                style: monoStyle(
                                  context,
                                  size: 12.5,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${d.active}/${d.sub}${d.pid > 0 ? ' · pid ${d.pid}' : ''}${d.description.isEmpty ? '' : ' · ${d.description}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'View logs',
                          icon: Icon(
                            Icons.article_outlined,
                            size: 19,
                            color: colors.textMuted,
                          ),
                          onPressed: () => _daemonLogsSheet(d),
                        ),
                        IconButton(
                          tooltip: 'Stop unit',
                          icon: Icon(
                            Icons.power_settings_new_rounded,
                            size: 19,
                            color: colors.danger,
                          ),
                          onPressed: () async {
                            final ok = await confirmDialog(
                              context,
                              title: 'Stop ${d.unit}?',
                              message: 'Kills the unit on the desktop. Services that depend on it stop until started again.',
                              confirm: 'Stop',
                              destructive: true,
                            );
                            if (ok == true && c.companion != null) {
                              try {
                                await c.companion!.killDaemon(d.unit);
                                if (mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Stop signal sent to ${d.unit}',
                                      ),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                              } catch (e) {
                                if (mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Failed: $e'),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                              }
                              _refresh(silent: true);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _Gauge extends StatelessWidget {
  final String label;
  final double value;
  final double fraction;
  final String detail;
  final Color color;
  const _Gauge({
    required this.label,
    required this.value,
    required this.fraction,
    required this.detail,
    required this.color,
  });
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: colors.textMuted,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              Text(
                '${(fraction.clamp(0, 1) * 100).round()}%',
                style: monoStyle(
                  context,
                  size: 11,
                  color: color,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1),
              minHeight: 5,
              backgroundColor: colors.surfaceHigh,
              color: color,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: monoStyle(context, size: 10.5, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Quick desktop control sheet opened from the sessions sidebar.
Future<void> showDesktopControlSheet(BuildContext context) async {
  final c = AppScope.read(context);
  final colors = context.colors;
  final comp = c.companion;
  if (comp == null) {
    await showAppSheet<void>(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(
              'Desktop control',
              subtitle: 'HARVIS companion helper on port 18792',
            ),
            Text(
              'Companion not paired. Add the companion URL and pairing code in Pairing → More options. On the desktop run: python -m brain.mobile_companion',
              style: TextStyle(
                fontSize: 13,
                color: colors.textMuted,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
    return;
  }
  CompanionStats? stats;
  CompanionMedia? media;
  String? error;
  try {
    final res = await Future.wait([comp.stats(), comp.media()]);
    stats = res[0] as CompanionStats;
    media = res[1] as CompanionMedia;
  } catch (e) {
    error = '$e';
  }
  if (!context.mounted) return;
  await showAppSheet<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
              'Desktop control',
              subtitle: stats?.hostname ?? 'Companion connected',
            ),
            if (error != null) ...[
              Text(
                'Companion error: $error',
                style: TextStyle(fontSize: 12.5, color: colors.danger),
              ),
              const SizedBox(height: 8),
              const PairingPromptNotice(
                message: 'Token rejected or missing? Re-pair the desktop companion.',
                prompt: 'Give me a fresh HARVIS Mobile pairing QR code and companion code.',
              ),
            ],
            if (stats != null)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Pill(
                    label: 'CPU ${stats.cpuPercent.toStringAsFixed(0)}%',
                    icon: Icons.speed_rounded,
                    color: colors.primary,
                  ),
                  Pill(
                    label:
                        'RAM ${(stats.ramUsedMb / 1024).toStringAsFixed(1)}GB',
                    icon: Icons.memory_rounded,
                    color: colors.success,
                  ),
                  Pill(
                    label:
                        'Disk ${stats.diskUsedGb.toStringAsFixed(0)}/${stats.diskTotalGb.toStringAsFixed(0)}GB',
                    icon: Icons.storage_rounded,
                    color: colors.warning,
                  ),
                  Pill(
                    label: 'Battery ${stats.batteryPercent}%',
                    icon: stats.batteryCharging
                        ? Icons.battery_charging_full_rounded
                        : Icons.battery_std_rounded,
                    color: colors.secondary,
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous',
                  icon: const Icon(Icons.skip_previous_rounded),
                  onPressed: () => comp.mediaAction('previous'),
                ),
                IconButton.filledTonal(
                  iconSize: 28,
                  tooltip: 'Play / pause',
                  icon: Icon(
                    media?.status == 'Playing'
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  onPressed: () async {
                    await comp.mediaAction('play_pause');
                    final m2 = await comp.media();
                    if (ctx.mounted) setS(() => media = m2);
                  },
                ),
                IconButton(
                  tooltip: 'Next',
                  icon: const Icon(Icons.skip_next_rounded),
                  onPressed: () => comp.mediaAction('next'),
                ),
                const SizedBox(width: 10),
                IconButton(
                  tooltip: media?.muted == true ? 'Unmute' : 'Mute',
                  icon: Icon(
                    media?.muted == true
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                  ),
                  onPressed: () async {
                    await comp.mediaAction('mute');
                    final m2 = await comp.media();
                    if (ctx.mounted) setS(() => media = m2);
                  },
                ),
              ],
            ),
            if (media != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${media!.title.isEmpty ? media!.player : media!.title} · vol ${media!.volume}% · bright ${media!.brightness}% · ${media!.status}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              'Open the Desktop tab for screenshots, remote input, sliders and daemons.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.textFaint),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RemoteInputSheet extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic> payload, String label)
  onSendInput;
  const _RemoteInputSheet({required this.onSendInput});
  @override
  State<_RemoteInputSheet> createState() => _RemoteInputSheetState();
}

class _RemoteInputSheetState extends State<_RemoteInputSheet> {
  final TextEditingController _textCtrl = TextEditingController();

  @override
  void dispose() {
    _textCtrl.dispose();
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
          const SheetHeader(
            'Remote input',
            subtitle: 'Type text or send keys to the desktop',
          ),
          TextField(
            controller: _textCtrl,
            decoration: const InputDecoration(
              labelText: 'Text to type',
              prefixIcon: Icon(Icons.keyboard_rounded),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilledButton.icon(
                onPressed: () {
                  final t = _textCtrl.text;
                  if (t.isEmpty) return;
                  widget.onSendInput({
                    'type': 'type',
                    'text': t,
                  }, 'Typed ${t.length} characters');
                  _textCtrl.clear();
                },
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('Type'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final t = _textCtrl.text;
                  if (t.isEmpty) return;
                  widget.onSendInput({'type': 'type', 'text': t}, 'Typed text');
                  widget.onSendInput({
                    'type': 'key',
                    'key': 'enter',
                  }, 'Enter pressed');
                  _textCtrl.clear();
                },
                icon: const Icon(Icons.keyboard_return_rounded, size: 16),
                label: const Text('Type + Enter'),
              ),
            ],
          ),
          const SectionTitle('Keys'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in const [
                'enter',
                'esc',
                'tab',
                'backspace',
                'up',
                'down',
                'left',
                'right',
                'ctrl+c',
                'ctrl+v',
                'f11',
                'super',
              ])
                ActionChip(
                  label: Text(k, style: monoStyle(context, size: 11.5)),
                  onPressed: () => widget.onSendInput({
                    'type': 'key',
                    'key': k,
                  }, '$k pressed'),
                ),
            ],
          ),
          const SectionTitle('Scroll'),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => widget.onSendInput({
                    'type': 'scroll',
                    'dy': -5,
                  }, 'Scrolled up'),
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  label: const Text('Up'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => widget.onSendInput({
                    'type': 'scroll',
                    'dy': 5,
                  }, 'Scrolled down'),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  label: const Text('Down'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tap the screenshot to click at that spot. The arrows button on the screenshot toolbar nudges the pointer.',
            style: TextStyle(
              fontSize: 11.5,
              color: colors.textFaint,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompanionPairingCard extends StatefulWidget {
  final String initialUrl;
  final VoidCallback onPaired;
  const _CompanionPairingCard({
    required this.initialUrl,
    required this.onPaired,
  });
  @override
  State<_CompanionPairingCard> createState() => _CompanionPairingCardState();
}

class _CompanionPairingCardState extends State<_CompanionPairingCard> {
  late final TextEditingController _url = TextEditingController(
    text: widget.initialUrl,
  );
  final TextEditingController _code = TextEditingController();
  bool _checking = false;
  bool? _reachable;
  bool _pairing = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkHealth());
  }

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _checkHealth() async {
    final url = _url.text.trim();
    if (url.isEmpty || _checking) return;
    setState(() {
      _checking = true;
      _statusMsg = null;
    });
    final cc = HarvCompanionClient(baseUrl: url, token: '');
    final ok = await cc.health();
    await cc.dispose();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _reachable = ok;
      _statusMsg = ok
          ? 'Companion service is reachable at $url'
          : 'Cannot reach companion at $url';
    });
  }

  Future<void> _pair() async {
    if (_pairing) return;
    setState(() {
      _pairing = true;
      _statusMsg = null;
    });
    final c = AppScope.read(context);
    final err = await c.pairCompanion(_url.text.trim(), _code.text.trim());
    if (!mounted) return;
    setState(() {
      _pairing = false;
      _statusMsg = err;
    });
    if (err == null) {
      widget.onPaired();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.read(context);
    final colors = context.colors;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.settings_remote_outlined,
                    size: 22,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Connect Desktop Companion',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colors.text,
                          ),
                        ),
                        Text(
                          'Screenshots, remote mouse/keyboard, volume, brightness, daemons & file uploads.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _url,
                decoration: InputDecoration(
                  labelText: 'Companion URL',
                  hintText: 'http://127.0.0.1:18792',
                  prefixIcon: const Icon(Icons.link_rounded),
                  suffixIcon: IconButton(
                    tooltip: 'Test connection',
                    onPressed: _checking ? null : _checkHealth,
                    icon: _checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _reachable == true
                                ? Icons.check_circle_rounded
                                : (_reachable == false
                                      ? Icons.error_outline_rounded
                                      : Icons.wifi_find_rounded),
                            color: _reachable == true
                                ? colors.success
                                : (_reachable == false
                                      ? colors.danger
                                      : colors.textMuted),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '6-digit companion code',
                  hintText: 'Enter code from desktop',
                  prefixIcon: Icon(Icons.pin_outlined),
                ),
              ),
              if (_statusMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontSize: 12,
                    color:
                        _reachable == true &&
                            _pairing == false &&
                            !_statusMsg!.contains('fail') &&
                            !_statusMsg!.contains('Cannot')
                        ? colors.success
                        : colors.danger,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _pairing ? null : _pair,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                icon: _pairing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link_rounded, size: 18),
                label: Text(_pairing ? 'Connecting…' : 'Connect Companion'),
              ),
              const SizedBox(height: 10),
              Text(
                'Generate a pair code on the desktop with:\npython -m brain.mobile_companion --pair-code',
                style: monoStyle(context, size: 11, color: colors.textMuted),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: c.retryConnection,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Reconnect profile'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
