import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// Shared HARVIS version (keep in sync with pubspec.yaml and repo VERSION).
const String kHarvisVersion = '1.0.4';
const String _kLatestReleaseUrl =
    'https://api.github.com/repos/HaroldMth/harvis/releases/latest';

class UpdateInfo {
  final String current;
  final String latest;
  final String tagName;
  final String releaseUrl;
  final String apkUrl;
  final String apkName;
  final int apkSize;
  final String notes;
  final bool available;

  const UpdateInfo({
    required this.current,
    required this.latest,
    required this.tagName,
    required this.releaseUrl,
    required this.apkUrl,
    required this.apkName,
    required this.apkSize,
    required this.notes,
    required this.available,
  });
}

class AppUpdater {
  static const MethodChannel _ch = MethodChannel('harvis/updater');

  static List<int> _parseVer(String raw) {
    final matches = RegExp(r'\d+').allMatches(raw);
    if (matches.isEmpty) return const [0];
    return matches.take(4).map((m) => int.parse(m.group(0)!)).toList();
  }

  static bool _isNewer(String latest, String current) {
    final a = _parseVer(latest);
    final b = _parseVer(current);
    final n = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
  }

  static Future<UpdateInfo> checkForUpdate() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(_kLatestReleaseUrl));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'harvis-mobile/$kHarvisVersion');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode == 403 || resp.statusCode == 429) {
        throw const HttpException('GitHub limit reached. Try again later.');
      }
      if (resp.statusCode != 200) {
        throw HttpException('GitHub returned HTTP ${resp.statusCode}');
      }
      final body = await resp.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tag = '${json['tag_name'] ?? ''}'.trim();
      final latest = tag.replaceFirst(RegExp(r'^[vV]'), '');
      final assets = (json['assets'] as List?) ?? const [];

      String apkUrl = '';
      String apkName = '';
      int apkSize = 0;
      for (final raw in assets) {
        if (raw is! Map) continue;
        final name = '${raw['name'] ?? ''}';
        if (name.toLowerCase().endsWith('.apk')) {
          apkName = name;
          apkUrl = '${raw['browser_download_url'] ?? ''}';
          apkSize = (raw['size'] as num?)?.toInt() ?? 0;
          break;
        }
      }

      return UpdateInfo(
        current: kHarvisVersion,
        latest: latest,
        tagName: tag,
        releaseUrl: '${json['html_url'] ?? ''}',
        apkUrl: apkUrl,
        apkName: apkName,
        apkSize: apkSize,
        notes: '${json['body'] ?? ''}'.trim(),
        available: latest.isNotEmpty && _isNewer(latest, kHarvisVersion),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> downloadApk(
    UpdateInfo info, {
    void Function(double progress, int received, int total)? onProgress,
  }) async {
    final cacheDirPath = await _ch.invokeMethod<String>('cacheDir');
    final dir = Directory(cacheDirPath ?? Directory.systemTemp.path);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final fileName = info.apkName.isNotEmpty ? info.apkName : 'harvis-update.apk';
    final dest = File('${dir.path}/$fileName');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(info.apkUrl));
      req.headers.set('User-Agent', 'harvis-mobile/$kHarvisVersion');
      req.followRedirects = true;
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw HttpException('Download failed (HTTP ${resp.statusCode})');
      }
      final total = resp.contentLength > 0 ? resp.contentLength : info.apkSize;
      final sink = dest.openWrite();
      var received = 0;
      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        if (onProgress != null && total > 0) {
          onProgress((received / total).clamp(0.0, 1.0), received, total);
        }
      }
      await sink.flush();
      await sink.close();
      return dest.path;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> installApk(String path) async {
    await _ch.invokeMethod<bool>('installApk', {'path': path});
  }

  static Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _UpdateDialog(info: info),
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  final UpdateInfo info;
  const _UpdateDialog({required this.info});
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _status;
  String? _error;

  Future<void> _startUpdate() async {
    if (widget.info.apkUrl.isEmpty) {
      setState(() => _error = 'No APK attached to this release.');
      return;
    }
    setState(() {
      _downloading = true;
      _error = null;
      _progress = 0;
      _status = 'Downloading ${widget.info.apkName}…';
    });
    try {
      final path = await AppUpdater.downloadApk(
        widget.info,
        onProgress: (p, received, total) {
          if (!mounted) return;
          final mb = (received / (1024 * 1024)).toStringAsFixed(1);
          final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
          setState(() {
            _progress = p;
            _status = 'Downloading… $mb / $totMb MB';
          });
        },
      );
      if (!mounted) return;
      setState(() => _status = 'Opening Android installer…');
      await AppUpdater.installApk(path);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final info = widget.info;
    final notePreview = info.notes.isEmpty
        ? 'A newer version of HARVIS Mobile is ready to install.'
        : (info.notes.length > 360 ? '${info.notes.substring(0, 360)}…' : info.notes);
    return AlertDialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.border),
      ),
      title: Text(
        'Version ${info.latest} is available',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Installed: v${info.current}  →  Latest: v${info.latest}',
            style: TextStyle(fontSize: 12.5, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          Text(
            notePreview,
            style: TextStyle(fontSize: 12.5, color: c.text, height: 1.4),
          ),
          if (_downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            if (_status != null) ...[
              const SizedBox(height: 6),
              Text(_status!, style: TextStyle(fontSize: 12, color: c.textMuted)),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 12, color: c.danger)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _downloading ? null : () => Navigator.pop(context),
          child: Text('Later', style: TextStyle(color: c.textMuted)),
        ),
        FilledButton(
          onPressed: _downloading ? null : _startUpdate,
          child: Text(_downloading ? 'Updating…' : 'Install update'),
        ),
      ],
    );
  }
}
