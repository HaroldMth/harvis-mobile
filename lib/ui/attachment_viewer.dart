import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/theme.dart';
import '../protocol/attachments.dart';
import '../protocol/companion.dart';
import 'harvis_icons.dart';
import 'indicators.dart';
import 'widgets.dart';
import 'chat_style.dart';

/// HARVIS attachment card shown inline in assistant turns.
class AttachmentCard extends StatefulWidget {
  final AttachmentRecord record;
  final HarvCompanionClient? client;
  const AttachmentCard({super.key, required this.record, this.client});

  @override
  State<AttachmentCard> createState() => _AttachmentCardState();
}

class _AttachmentCardState extends State<AttachmentCard> {
  int? _running;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _run(AttachmentButton button, int index) async {
    if (_running != null) return;
    final client = widget.client;
    final record = widget.record;
    if (client == null) {
      _toast('Connect the HARVIS desktop companion to run "${button.label}".');
      return;
    }
    // Lock before the dialog so a double tap cannot queue the action twice.
    setState(() => _running = index);
    try {
      if (button.confirm) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Run this action?'),
            content: Text(button.label),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Run')),
            ],
          ),
        );
        if (ok != true) return;
      }
      var id = record.id;
      if (id.isEmpty && record.filePath.isNotEmpty) {
        final resolved = await client.resolveAttachment(filePath: record.filePath, title: record.title);
        id = resolved?.id ?? '';
      }
      if (id.isEmpty) throw StateError('Attachment record ID missing');
      final result = await client.attachmentAction(id, index, confirm: true);
      _toast('${result['log'] ?? 'Ran: ${button.label}'}');
    } catch (e) {
      _toast('"${button.label}" failed: $e');
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  String _subtitle() {
    final kind = widget.record.kind;
    final label = kind.isEmpty ? 'File' : '${kind[0].toUpperCase()}${kind.substring(1)}';
    // Handles both Linux and Windows paths, and trailing slashes.
    final parts = widget.record.filePath.trim().split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? label : '$label, ${parts.last}';
  }

  Future<void> _copyPath() async {
    await Clipboard.setData(ClipboardData(text: widget.record.filePath));
    _toast('Path copied');
  }

  Widget _button(BuildContext context, int i) {
    final colors = context.colors;
    final button = widget.record.buttons[i];
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
    const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 8);
    const textStyle = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);
    final onPressed = _running == null ? () => _run(button, i) : null;
    final child = _running == i
        ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(button.label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return button.isPrimary
        ? FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              padding: padding,
              minimumSize: const Size(64, 36),
              shape: shape,
              textStyle: textStyle,
            ),
            onPressed: onPressed,
            child: child,
          )
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.text,
              side: BorderSide(color: colors.borderStrong),
              padding: padding,
              minimumSize: const Size(64, 36),
              shape: shape,
              textStyle: textStyle,
            ),
            onPressed: onPressed,
            child: child,
          );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final record = widget.record;
    final summary = record.summary.trim();
    final chat = context.isChat;
    // Material (not a decorated Container) so the tap ripple is visible.
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Material(
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: chat ? BorderSide.none : BorderSide(color: colors.border),
        ),
        child: InkWell(
          onTap: () => showAttachmentViewer(context, record, widget.client),
          onLongPress: record.filePath.isEmpty ? null : _copyPath,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: chat ? 36 : 40,
                      height: chat ? 36 : 40,
                      alignment: Alignment.center,
                      decoration: chat ? BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(8)) : ShapeDecoration(
                        color: colors.surfaceRaised,
                        shape: BeveledRectangleBorder(
                          borderRadius: const BorderRadius.only(topRight: Radius.circular(10)),
                          side: BorderSide(color: colors.borderStrong),
                        ),
                      ),
                      child: HarvIcon(record.kind, size: chat ? 17 : 22, color: chat ? colors.text : colors.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            record.title.isEmpty ? 'Attachment' : record.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _subtitle(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: chat ? TextStyle(fontSize: 13, color: colors.textMuted) : monoStyle(context, size: 11.5, color: colors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    HarvIcon('open', size: 16, color: colors.textMuted),
                  ],
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, height: 1.38, color: colors.textMuted),
                  ),
                ],
                if (record.buttons.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [for (var i = 0; i < record.buttons.length; i++) _button(context, i)],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAttachmentViewer(BuildContext context, AttachmentRecord record, HarvCompanionClient? client) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.97,
      builder: (ctx, scroll) => _AttachmentViewerBody(record: record, client: client, scroll: scroll),
    ),
  );
}

List<List<String>> _fit(Object? rows, int width) => ((rows as List?) ?? const []).map((r) {
      final cells = (r as List).map((c) => '$c').toList();
      return List.generate(width, (i) => i < cells.length ? cells[i] : '');
    }).toList();

class _AttachmentViewerBody extends StatefulWidget {
  final AttachmentRecord record;
  final HarvCompanionClient? client;
  final ScrollController scroll;
  const _AttachmentViewerBody({required this.record, required this.client, required this.scroll});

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
      var id = widget.record.id;
      if (id.isEmpty && widget.record.filePath.isNotEmpty) {
        final resolved = await c.resolveAttachment(filePath: widget.record.filePath, title: widget.record.title);
        id = resolved?.id ?? '';
      }
      if (id.isEmpty) throw StateError('Attachment record ID missing');
      final v = await c.attachmentView(id);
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
    final record = widget.record;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(color: colors.borderStrong, borderRadius: BorderRadius.circular(99)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              HarvIcon(record.kind, size: 24, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      record.title.isEmpty ? 'Attachment' : record.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: colors.text),
                    ),
                    Text(
                      record.filePath.isEmpty ? record.kind : record.filePath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, size: 20, color: colors.text),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.border),
        Expanded(
          child: _loading
              ? const Center(child: HarvSpinner())
              : _error != null
                  ? _OfflineFallbackView(record: record, error: _error!, scroll: widget.scroll)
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
    final scroll = widget.scroll;

    switch (v.kind) {
      case 'markdown':
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          children: [MarkdownBlock(text, selectable: true)],
        );
      case 'image':
        return Container(
          color: colors.background,
          child: InteractiveViewer(
            maxScale: 6,
            child: Center(
              child: Image.network(
                raw,
                headers: headers,
                fit: BoxFit.contain,
                loadingBuilder: (_, child, progress) => progress == null ? child : const HarvSpinner(),
                errorBuilder: (_, __, ___) => Text('Image failed to load', style: TextStyle(color: colors.textMuted)),
              ),
            ),
          ),
        );
      case 'html':
        return _WebView(child: _htmlView(w['source'] ?? ''));
      case 'diff':
        return _DiffPane(text: text, scroll: scroll);
      case 'log':
        return _LogView(text: text, scroll: scroll);
      case 'config':
      case 'code':
        return _CodeView(text: text, scroll: scroll);
      case 'table':
        final head = ((w['headers'] as List?) ?? const []).map((e) => '$e').toList();
        return _TableView(headers: head, rows: _fit(w['rows'], head.length), scroll: scroll);
      case 'audio':
        return _AudioView(url: raw, headers: headers, player: _audio);
      case 'video':
        return _WebView(child: '<video controls style="width:100%;height:80vh" src="$raw"></video>');
      case 'diagram':
        final body = w['raw_url'] != null
            ? '<img style="max-width:100%" src="$raw"/>'
            : '<pre>${const HtmlEscape().convert(text)}</pre>';
        return _WebView(child: '<div style="padding:12px;background:#fff;color:#111">$body</div>');
      case 'pdf':
        // Android WebView cannot render PDFs, so say so instead of showing a blank page.
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('PDF preview is not available on this device yet.', style: TextStyle(color: colors.text)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => copyWithToast(context, v.path, label: 'Path copied'),
                child: const Text('Copy path'),
              ),
            ],
          ),
        );
      case 'archive':
        return _ArchiveView(view: v, client: c, scroll: scroll);
      case 'sqlite':
        return _SqliteView(viewer: w, scroll: scroll);
      default:
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          children: [
            if ('${w['preview'] ?? ''}'.isNotEmpty)
              SelectableText('${w['preview']}', style: TextStyle(color: colors.text, fontSize: 13.5)),
            const SizedBox(height: 10),
            if ('${w['hex'] ?? ''}'.isNotEmpty)
              SelectableText('hex: ${w['hex']}', style: monoStyle(context, size: 11, color: colors.textMuted)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => copyWithToast(context, v.path, label: 'Path copied'),
              child: const Text('Copy path'),
            ),
          ],
        );
    }
  }

  String _htmlView(Object source) {
    return '<!doctype html><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; img-src data: https:; style-src \'unsafe-inline\'; script-src \'unsafe-inline\'"><body>$source</body>';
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
              Text(error, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.warning)),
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
          OutlinedButton(
            onPressed: () => copyWithToast(context, record.filePath, label: 'Path copied'),
            child: const Text('Copy file path'),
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
        onNavigationRequest: (req) => req.url.startsWith('about:') || req.url.startsWith('data:')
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
  final ScrollController scroll;
  const _CodeView({required this.text, required this.scroll});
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
              TextButton(onPressed: () => copyWithToast(context, text, label: 'Copied'), child: const Text('Copy')),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: colors.codeBackground,
            child: ListView.builder(
              controller: scroll,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              itemCount: lines.length,
              itemBuilder: (ctx, i) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 42,
                    child: Text('${i + 1}', textAlign: TextAlign.right, style: monoStyle(context, size: 11, color: colors.textFaint)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: SelectableText(lines[i], style: monoStyle(context, size: 12, color: colors.text))),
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
  final ScrollController scroll;
  const _TableView({required this.headers, required this.rows, required this.scroll});
  @override
  State<_TableView> createState() => _TableViewState();
}

class _TableViewState extends State<_TableView> {
  late final List<List<String>> _rows = List.of(widget.rows);
  int? _sort;
  bool _asc = true;

  void _doSort(int i, bool _) {
    setState(() {
      _asc = _sort == i ? !_asc : true;
      _sort = i;
      _rows.sort((a, b) {
        final x = num.tryParse(a[i]), y = num.tryParse(b[i]);
        final order = x != null && y != null ? x.compareTo(y) : a[i].compareTo(b[i]);
        return _asc ? order : -order;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (widget.headers.isEmpty) return const Center(child: Text('This table is empty.'));
    return SingleChildScrollView(
      controller: widget.scroll,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          sortColumnIndex: _sort,
          sortAscending: _asc,
          headingTextStyle: TextStyle(fontWeight: FontWeight.w700, color: colors.text),
          dataTextStyle: TextStyle(color: colors.text),
          columns: [for (final h in widget.headers) DataColumn(label: Text(h), onSort: _doSort)],
          rows: [for (final r in _rows) DataRow(cells: [for (final c in r) DataCell(Text(c))])],
        ),
      ),
    );
  }
}

class _DiffPane extends StatefulWidget {
  final String text;
  final ScrollController scroll;
  const _DiffPane({required this.text, required this.scroll});
  @override
  State<_DiffPane> createState() => _DiffPaneState();
}

class _DiffPaneState extends State<_DiffPane> {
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
            controller: widget.scroll,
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
  final ScrollController scroll;
  const _LogView({required this.text, required this.scroll});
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
            child: ListView.builder(
              controller: widget.scroll,
              padding: const EdgeInsets.all(10),
              itemCount: rows.length,
              itemBuilder: (ctx, i) => SelectableText(rows[i], style: monoStyle(context, size: 11, color: colors.text)),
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
  final AudioPlayer player;
  const _AudioView({required this.url, required this.headers, required this.player});

  Future<void> _play(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await player.setAudioSource(AudioSource.uri(Uri.parse(url), headers: headers));
      unawaited(player.play());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not play audio: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton(onPressed: () => _play(context), child: const Text('Load and play')),
          TextButton(onPressed: player.pause, child: const Text('Pause')),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final s in const [1.0, 1.5, 2.0])
                TextButton(onPressed: () => player.setSpeed(s), child: Text('${s}x')),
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
  final ScrollController scroll;
  const _ArchiveView({required this.view, required this.client, required this.scroll});
  @override
  State<_ArchiveView> createState() => _ArchiveViewState();
}

class _ArchiveViewState extends State<_ArchiveView> {
  String? _preview;
  String? _entry;

  Future<void> _open(String name) async {
    String title = name, body;
    try {
      final r = await widget.client.attachmentView(widget.view.id, entry: name);
      final prev = (r.viewer['preview'] as Map?) ?? const {};
      body = '${prev['text'] ?? '(binary)'}';
    } catch (e) {
      title = 'Could not open $name';
      body = '$e';
    }
    if (!mounted) return;
    setState(() {
      _entry = title;
      _preview = body;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final entries = ((widget.view.viewer['entries'] as List?) ?? const []).whereType<Map>();
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: widget.scroll,
            children: [
              for (final e in entries)
                ListTile(
                  dense: true,
                  title: Text('${e['name']}', style: TextStyle(color: colors.text)),
                  subtitle: Text(e['is_dir'] == true ? 'Folder' : '${e['size']} B', style: TextStyle(color: colors.textMuted)),
                  trailing: e['is_dir'] == true ? null : HarvIcon('open', size: 16, color: colors.textMuted),
                  onTap: e['is_dir'] == true ? null : () => _open('${e['name']}'),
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
  final ScrollController scroll;
  const _SqliteView({required this.viewer, required this.scroll});
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tables = ((viewer['tables'] as List?) ?? const []).whereType<Map>();
    final preview = (viewer['preview'] as Map?) ?? const {};
    final cols = ((preview['columns'] as List?) ?? const []).map((e) => '$e').toList();
    final rows = _fit(preview['rows'], cols.length);
    final bold = TextStyle(fontWeight: FontWeight.w700, color: colors.text);
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(12),
      children: [
        Text('${tables.length} tables, read-only', style: bold),
        for (final t in tables)
          ListTile(
            dense: true,
            title: Text('${t['name']}', style: TextStyle(color: colors.text)),
            trailing: Text('${t['rows']} rows', style: TextStyle(color: colors.textMuted)),
          ),
        const Divider(),
        if (cols.isNotEmpty) ...[
          Text('Preview: ${preview['table']}', style: bold),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [for (final c in cols) DataColumn(label: Text(c))],
              rows: [for (final r in rows) DataRow(cells: [for (final c in r) DataCell(Text(c))])],
            ),
          ),
        ],
        const Divider(),
        SelectableText('${viewer['schema'] ?? ''}', style: monoStyle(context, size: 11, color: colors.textMuted)),
      ],
    );
  }
}