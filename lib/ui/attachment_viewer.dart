import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/theme.dart';
import '../protocol/attachments.dart';
import '../protocol/companion.dart';
import 'widgets.dart';

/// Claude-inspired inline attachment card shown inside assistant turns.
/// Optional (0..N per turn) with 0..2 model-authored action buttons.
class AttachmentCard extends StatelessWidget {
  final AttachmentRecord record;
  final HarvCompanionClient? client;
  const AttachmentCard({super.key, required this.record, this.client});

  static const _icons = {
    'markdown': Icons.article_outlined,
    'image': Icons.image_outlined,
    'html': Icons.code_outlined,
    'diff': Icons.difference_outlined,
    'log': Icons.receipt_long_outlined,
    'config': Icons.settings_outlined,
    'table': Icons.table_chart_outlined,
    'code': Icons.code_rounded,
    'audio': Icons.audiotrack_outlined,
    'video': Icons.videocam_outlined,
    'diagram': Icons.account_tree_outlined,
    'pdf': Icons.picture_as_pdf_outlined,
    'archive': Icons.inventory_2_outlined,
    'sqlite': Icons.storage_outlined,
    'fallback': Icons.insert_drive_file_outlined,
  };

  Future<void> _tapButton(BuildContext context, AttachmentButton b, int idx) async {
    final c = client;
    if (c == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Desktop companion unavailable — cannot run "${b.label}".'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    if (b.confirm) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm action'),
          content: Text(b.label),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      var attId = record.id;
      if (attId.isEmpty && record.filePath.isNotEmpty) {
        final resolved = await c.resolveAttachment(filePath: record.filePath, title: record.title);
        attId = resolved?.id ?? '';
      }
      if (attId.isEmpty) throw StateError('Attachment record ID missing');
      final r = await c.attachmentAction(attId, idx, confirm: true);
      if (!context.mounted) return;
      final log = '${r['log'] ?? '▶ Action: ${b.label}'}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(log), behavior: SnackBarBehavior.floating),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  String _subtitle() {
    final kindLabel = record.kind.isEmpty
        ? 'FILE'
        : '${record.kind[0].toUpperCase()}${record.kind.substring(1)}';
    final path = record.filePath.trim();
    if (path.isEmpty) return kindLabel;
    final parts = path.split('/');
    final fileName = parts.isNotEmpty ? parts.last : path;
    return '$kindLabel · ${fileName.isNotEmpty ? fileName : path}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 2),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showAttachmentViewer(context, record, client),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.surfaceRaised,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: colors.border),
                    ),
                    child: Icon(
                      _icons[record.kind] ?? Icons.insert_drive_file_outlined,
                      size: 19,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          record.title.isEmpty ? 'Attachment' : record.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colors.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _subtitle(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(context, size: 11.5, color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.ios_share_rounded, size: 19, color: colors.textMuted),
                ],
              ),
              if (record.summary.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  record.summary.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.38,
                    color: colors.textMuted,
                  ),
                ),
              ],
              if (record.buttons.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < record.buttons.length; i++)
                      if (record.buttons[i].isPrimary)
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            minimumSize: const Size(0, 36),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          onPressed: () => _tapButton(context, record.buttons[i], i),
                          child: Text(record.buttons[i].label),
                        )
                      else
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.text,
                            side: BorderSide(color: colors.borderStrong),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            minimumSize: const Size(0, 36),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                          ),
                          onPressed: () => _tapButton(context, record.buttons[i], i),
                          child: Text(record.buttons[i].label),
                        ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showAttachmentViewer(
  BuildContext context,
  AttachmentRecord record,
  HarvCompanionClient? client,
) {
  final colors = context.colors;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.97,
      builder: (ctx, scroll) => _AttachmentViewerBody(
        record: record,
        client: client,
        scroll: scroll,
      ),
    ),
  );
}

class _AttachmentViewerBody extends StatefulWidget {
  final AttachmentRecord record;
  final HarvCompanionClient? client;
  final ScrollController scroll;
  const _AttachmentViewerBody({
    required this.record,
    required this.client,
    required this.scroll,
  });

  @override
  State<_AttachmentViewerBody> createState() => _AttachmentViewerBodyState();
}

class _AttachmentViewerBodyState extends State<_AttachmentViewerBody> {
  AttachmentView? _view;
  String? _error;
  bool _loading = true;
  final AudioPlayer _audio = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = widget.client;
    if (c == null) {
      setState(() {
        _loading = false;
        _error = 'Desktop companion not connected.';
      });
      return;
    }
    try {
      var attId = widget.record.id;
      if (attId.isEmpty && widget.record.filePath.isNotEmpty) {
        final resolved = await c.resolveAttachment(filePath: widget.record.filePath, title: widget.record.title);
        attId = resolved?.id ?? '';
      }
      if (attId.isEmpty) throw StateError('Attachment record ID missing');
      final v = await c.attachmentView(attId);
      if (!mounted) return;
      setState(() {
        _view = v;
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

  @override
  void dispose() {
    _audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: colors.borderStrong,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.record.title.isEmpty ? 'Attachment' : widget.record.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: colors.text),
                    ),
                    Text(
                      '${widget.record.kind}${widget.record.filePath.isNotEmpty ? ' · ${widget.record.filePath}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              Material(
                color: colors.surfaceRaised,
                shape: CircleBorder(side: BorderSide(color: colors.border)),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.pop(context),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(Icons.close_rounded, size: 18, color: colors.text),
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.border),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _error != null
                  ? _OfflineFallbackView(record: widget.record, error: _error!, scroll: widget.scroll)
                  : _render(context, _view!),
        ),
      ],
    );
  }

  Widget _render(BuildContext context, AttachmentView v) {
    final c = widget.client!;
    final colors = context.colors;
    final w = v.viewer;
    final raw = c.attachmentRawUrl(v.id);
    final headers = c.authHeaders;
    final text = '${w['text'] ?? w['source'] ?? ''}';

    switch (v.kind) {
      case 'markdown':
        return ListView(
          controller: widget.scroll,
          padding: const EdgeInsets.all(16),
          children: [MarkdownBlock(text, selectable: true)],
        );
      case 'image':
        return Container(
          color: colors.background,
          child: InteractiveViewer(
            maxScale: 6,
            child: Center(child: Image.network(raw, headers: headers, fit: BoxFit.contain)),
          ),
        );
      case 'html':
        return _WebView(child: _htmlView(w['source'] ?? ''));
      case 'diff':
        return _DiffView(text: text);
      case 'log':
        return _LogView(text: text);
      case 'config':
      case 'code':
        return _CodeView(text: text);
      case 'table':
        return _TableView(
          headers: ((w['headers'] as List?) ?? const []).map((e) => '$e').toList(),
          rows: ((w['rows'] as List?) ?? const [])
              .map((r) => (r as List).map((cell) => '$cell').toList())
              .toList(),
        );
      case 'audio':
        return _AudioView(url: raw, headers: headers, player: _audio);
      case 'video':
        return _WebView(child: '<video controls style="width:100%;height:80vh" src="$raw"></video>');
      case 'diagram':
        return _WebView(
          child:
              '<div style="padding:12px;background:#fff;color:#111">${w['raw_url'] != null ? '<img style="max-width:100%" src="$raw"/>' : '<pre>${const HtmlEscape().convert(text)}</pre>'}</div>',
        );
      case 'pdf':
        return _WebView(child: '<iframe src="$raw" style="width:100%;height:85vh;border:0"></iframe>');
      case 'archive':
        return _ArchiveView(view: v, client: c);
      case 'sqlite':
        return _SqliteView(viewer: w);
      default:
        return ListView(
          controller: widget.scroll,
          padding: const EdgeInsets.all(16),
          children: [
            if ('${w['preview'] ?? ''}'.isNotEmpty)
              SelectableText('${w['preview']}', style: TextStyle(color: colors.text, fontSize: 13.5)),
            const SizedBox(height: 10),
            if ('${w['hex'] ?? ''}'.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.codeBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: SelectableText('hex: ${w['hex'] ?? ''}', style: monoStyle(context, size: 11, color: colors.textMuted)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => copyWithToast(context, v.path, label: 'Path copied'),
              icon: const Icon(Icons.link_rounded),
              label: const Text('Copy path'),
            ),
          ],
        );
    }
  }

  String _htmlView(Object source) {
    final s = '$source';
    return '<!doctype html><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; img-src data: https:; style-src \'unsafe-inline\'; script-src \'unsafe-inline\'"><body>$s</body>';
  }
}

class _OfflineFallbackView extends StatelessWidget {
  final AttachmentRecord record;
  final String error;
  final ScrollController scroll;
  const _OfflineFallbackView({required this.record, required this.error, required this.scroll});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(16),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.cloud_off_rounded, size: 18, color: colors.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text),
                    ),
                  ),
                ],
              ),
              if (record.filePath.isNotEmpty) ...[
                const SizedBox(height: 8),
                SelectableText(record.filePath, style: monoStyle(context, size: 12, color: colors.textMuted)),
              ],
              if (record.summary.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(record.summary, style: TextStyle(fontSize: 13.5, height: 1.45, color: colors.text)),
              ],
            ],
          ),
        ),
        if (record.filePath.isNotEmpty) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => copyWithToast(context, record.filePath, label: 'Path copied'),
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy file path'),
          ),
        ],
      ],
    );
  }
}

class _WebView extends StatefulWidget {
  final String child;
  const _WebView({required this.child});
  @override
  State<_WebView> createState() => _WebViewState();
}

class _WebViewState extends State<_WebView> {
  late final WebViewController _c = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (req) =>
            req.url.startsWith('about:') || req.url.startsWith('data:')
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
      ),
    )
    ..loadHtmlString(widget.child);

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _c);
}

class _CodeView extends StatelessWidget {
  final String text;
  const _CodeView({required this.text});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lines = text.split('\n');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            children: [
              Text('${lines.length} lines', style: monoStyle(context, size: 11.5, color: colors.textMuted)),
              const Spacer(),
              TextButton.icon(
                onPressed: () => copyWithToast(context, text, label: 'Copied'),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: colors.codeBackground,
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              itemCount: lines.length,
              itemBuilder: (ctx, i) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 42,
                    child: Text(
                      '${i + 1}',
                      textAlign: TextAlign.right,
                      style: monoStyle(context, size: 11, color: colors.textFaint),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SelectableText(
                      lines[i],
                      style: monoStyle(context, size: 12, color: colors.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TableView extends StatefulWidget {
  final List<String> headers;
  final List<List<String>> rows;
  const _TableView({required this.headers, required this.rows});
  @override
  State<_TableView> createState() => _TableViewState();
}

class _TableViewState extends State<_TableView> {
  var _rows = <List<String>>[];
  int _sort = -1;
  bool _asc = true;

  @override
  void initState() {
    super.initState();
    _rows = List.of(widget.rows);
  }

  void _doSort(int i) {
    setState(() {
      if (_sort == i) {
        _asc = !_asc;
      } else {
        _sort = i;
        _asc = true;
      }
      _rows.sort((a, b) => _asc ? a[i].compareTo(b[i]) : b[i].compareTo(a[i]));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: DataTable(
          headingTextStyle: TextStyle(fontWeight: FontWeight.w700, color: colors.text),
          dataTextStyle: TextStyle(color: colors.text),
          columns: widget.headers
              .asMap()
              .entries
              .map((e) => DataColumn(label: Text(e.value), onSort: (i, a) => _doSort(i)))
              .toList(),
          rows: _rows
              .map((r) => DataRow(cells: r.map((cell) => DataCell(Text(cell))).toList()))
              .toList(),
        ),
      ),
    );
  }
}

class _DiffView extends StatefulWidget {
  final String text;
  const _DiffView({required this.text});
  @override
  State<_DiffView> createState() => _DiffViewState();
}

class _DiffViewState extends State<_DiffView> {
  bool _split = false;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SwitchListTile(
          title: const Text('Split view'),
          value: _split,
          onChanged: (v) => setState(() => _split = v),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: DiffView(patch: widget.text, sideBySide: _split),
          ),
        ),
      ],
    );
  }
}

class _LogView extends StatefulWidget {
  final String text;
  const _LogView({required this.text});
  @override
  State<_LogView> createState() => _LogViewState();
}

class _LogViewState extends State<_LogView> {
  String _q = '';
  final Set<String> _active = {'ERROR', 'WARN', 'INFO'};
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rows = widget.text.split('\n').where((l) {
      final u = l.toUpperCase();
      if (_q.isNotEmpty && !u.contains(_q.toUpperCase())) return false;
      if (u.contains('ERROR') || u.contains('FATAL')) return _active.contains('ERROR');
      if (u.contains('WARN')) return _active.contains('WARN');
      return _active.contains('INFO');
    }).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: TextField(
            decoration: const InputDecoration(hintText: 'Search log…', isDense: true),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final s in ['ERROR', 'WARN', 'INFO'])
              FilterChip(
                label: Text(s),
                selected: _active.contains(s),
                onSelected: (v) => setState(() => v ? _active.add(s) : _active.remove(s)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Container(
            color: colors.codeBackground,
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                for (final l in rows)
                  SelectableText(l, style: monoStyle(context, size: 11, color: colors.text)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AudioView extends StatelessWidget {
  final String url;
  final Map<String, String> headers;
  final AudioPlayer? player;
  const _AudioView({required this.url, required this.headers, required this.player});
  @override
  Widget build(BuildContext context) {
    final p = player;
    if (p == null) return const Center(child: Text('Audio unavailable'));
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            onPressed: () => p.setAudioSource(AudioSource.uri(Uri.parse(url), headers: headers)).then((_) => p.play()),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Load & play'),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final s in const [1.0, 1.5, 2.0])
                TextButton(onPressed: () => p.setSpeed(s), child: Text('${s}x')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArchiveView extends StatefulWidget {
  final AttachmentView view;
  final HarvCompanionClient client;
  const _ArchiveView({required this.view, required this.client});
  @override
  State<_ArchiveView> createState() => _ArchiveViewState();
}

class _ArchiveViewState extends State<_ArchiveView> {
  String? _preview;
  String? _entry;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final entries = ((widget.view.viewer['entries'] as List?) ?? const []).whereType<Map>();
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              for (final e in entries)
                ListTile(
                  dense: true,
                  title: Text('${e['name']}', style: TextStyle(color: colors.text)),
                  subtitle: Text('${e['size']} B', style: TextStyle(color: colors.textMuted)),
                  trailing: e['is_dir'] == true ? null : Icon(Icons.chevron_right_rounded, size: 16, color: colors.textMuted),
                  onTap: e['is_dir'] == true
                      ? null
                      : () async {
                          final r = await widget.client.attachmentView(widget.view.id, entry: '${e['name']}');
                          final prev = (r.viewer['preview'] as Map?) ?? const {};
                          setState(() {
                            _entry = '${e['name']}';
                            _preview = '${prev['text'] ?? '(binary)'}';
                          });
                        },
                ),
            ],
          ),
        ),
        if (_preview != null)
          Expanded(
            child: Container(
              color: colors.codeBackground,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_entry ?? '', style: TextStyle(fontWeight: FontWeight.w700, color: colors.text)),
                  const SizedBox(height: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      child: SelectableText(_preview!, style: monoStyle(context, size: 11, color: colors.text)),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SqliteView extends StatelessWidget {
  final Map<String, dynamic> viewer;
  const _SqliteView({required this.viewer});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tables = ((viewer['tables'] as List?) ?? const []).whereType<Map>();
    final preview = (viewer['preview'] as Map?) ?? const {};
    final cols = ((preview['columns'] as List?) ?? const []).map((e) => '$e').toList();
    final rows = ((preview['rows'] as List?) ?? const [])
        .map((r) => (r as List).map((c) => '$c').toList())
        .toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('${tables.length} tables · read-only', style: TextStyle(fontWeight: FontWeight.w700, color: colors.text)),
        for (final t in tables)
          ListTile(
            dense: true,
            title: Text('${t['name']}', style: TextStyle(color: colors.text)),
            trailing: Text('${t['rows']} rows', style: TextStyle(color: colors.textMuted)),
          ),
        const Divider(),
        if (cols.isNotEmpty) ...[
          Text('Preview: ${preview['table']}', style: TextStyle(fontWeight: FontWeight.w700, color: colors.text)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: cols.map((c) => DataColumn(label: Text(c))).toList(),
              rows: rows.map((r) => DataRow(cells: r.map((c) => DataCell(Text(c))).toList())).toList(),
            ),
          ),
        ],
        const Divider(),
        SelectableText('${viewer['schema'] ?? ''}', style: monoStyle(context, size: 11, color: colors.textMuted)),
      ],
    );
  }
}
