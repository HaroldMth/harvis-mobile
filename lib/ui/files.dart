import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../protocol/models.dart';
import '../state/controller.dart';
import 'widgets.dart';

/// Files, session diffs and git changes.
class FilesPage extends StatefulWidget {
  final String? initialFile;
  final int initialTab;
  const FilesPage({super.key, this.initialFile, this.initialTab = 0});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  late int _tab = widget.initialTab.clamp(0, 2);
  String _path = '';
  List<FsEntry> _entries = [];
  bool _loading = false;
  String? _error;
  bool _sideBySide = false;
  String _gitMode = 'working';
  final TextEditingController _search = TextEditingController();
  List<FsEntry> _findResults = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = AppScope.read(context);
      if (_tab == 0) _list('');
      if (_tab == 1) {
        c.fetchSessionDiff().then((_) {
          if (mounted && widget.initialFile != null && widget.initialFile!.isNotEmpty) _openDiffFor(widget.initialFile!);
        });
      }
      if (_tab == 2) c.fetchVcsDiff(_gitMode);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openDiffFor(String file) {
    final c = AppScope.read(context);
    final match = c.sessionDiffs.where((d) => d.file == file || file.endsWith('/${d.file}') || d.file.endsWith('/$file') || d.file.endsWith(file.split('/').last)).toList();
    if (match.isEmpty) return;
    final d = match.first;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _DiffDetailPage(diff: d, title: d.file)));
  }

  Future<void> _list(String path) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    var clean = path.trim();
    while (clean.length > 1 && clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final entries = await t.listFs(clean, directory: c.workspace);
        if (!mounted) return;
        setState(() {
          _path = clean;
          _entries = entries;
          _loading = false;
          _error = null;
        });
        return;
      } catch (e) {
        lastError = e;
        if (attempt == 0) {
          // The desktop can be busy for a moment while it boots the location.
          await Future<void>.delayed(const Duration(milliseconds: 600));
          if (!mounted) return;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = '$lastError';
    });
  }

  Future<void> _find(String q) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    if (q.trim().isEmpty) {
      setState(() => _findResults = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final res = await t.findFs(q.trim(), directory: c.workspace, limit: 40);
      if (!mounted) return;
      setState(() {
        _findResults = res;
        _searching = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text('Files', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text)),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: () {
            if (_tab == 0) _list(_path);
            if (_tab == 1) c.fetchSessionDiff();
            if (_tab == 2) c.fetchVcsDiff(_gitMode);
          }),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: colors.surfaceRaised, borderRadius: BorderRadius.circular(11), border: Border.all(color: colors.border)),
              child: Row(
                children: [
                  _seg('Files', 0, Icons.folder_outlined),
                  _seg('Changes', 1, Icons.difference_outlined),
                  _seg('Git', 2, Icons.call_split_rounded),
                ],
              ),
            ),
          ),
          Expanded(child: _tab == 0 ? _filesTab(context, c) : (_tab == 1 ? _diffTab(context, c) : _gitTab(context, c))),
        ],
      ),
    );
  }

  Widget _seg(String label, int i, IconData icon) {
    final colors = context.colors;
    final on = _tab == i;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          setState(() => _tab = i);
          final c = AppScope.read(context);
          if (i == 0 && _entries.isEmpty) _list(_path);
          if (i == 1) c.fetchSessionDiff();
          if (i == 2) c.fetchVcsDiff(_gitMode);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: on ? colors.surface : Colors.transparent, borderRadius: BorderRadius.circular(8)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: on ? colors.primary : colors.textMuted),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: on ? colors.text : colors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filesTab(BuildContext context, HarvController c) {
    final colors = context.colors;
    final parts = _path.split('/').where((p) => p.isNotEmpty).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Find files in ${c.workspace.split('/').last}…',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded, size: 16), onPressed: () { _search.clear(); _find(''); setState(() {}); }),
            ),
            onChanged: (v) {
              setState(() {});
              _find(v);
            },
          ),
        ),
        if (_search.text.trim().isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  InkWell(
                    onTap: () => _list(''),
                    child: Padding(padding: const EdgeInsets.only(right: 4), child: Text(c.workspace.split('/').last, style: monoStyle(context, size: 12, color: colors.primary, weight: FontWeight.w700))),
                  ),
                  for (var i = 0; i < parts.length; i++) ...[
                    Icon(Icons.chevron_right_rounded, size: 15, color: colors.textFaint),
                    InkWell(
                      onTap: () => _list(parts.sublist(0, i + 1).join('/')),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Text(parts[i], style: monoStyle(context, size: 12, color: i == parts.length - 1 ? colors.text : colors.textMuted)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _error != null
                  ? EmptyState(
                      icon: Icons.folder_off_outlined,
                      title: 'Cannot list files',
                      subtitle: _error,
                      action: OutlinedButton(onPressed: () => _list(_path), child: const Text('Retry')),
                    )
                  : _search.text.trim().isNotEmpty
                      ? _searching && _findResults.isEmpty
                          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                          : _findResults.isEmpty
                              ? EmptyState(icon: Icons.search_off_rounded, title: 'No files match', subtitle: 'Try another name fragment.')
                              : ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                                  itemCount: _findResults.length,
                                  itemBuilder: (ctx, i) => _entryTile(context, _findResults[i], absolute: true),
                                )
                      : _entries.isEmpty
                          ? EmptyState(icon: Icons.folder_open_rounded, title: 'Empty folder', subtitle: _path.isEmpty ? c.workspace : '$_path has no files.')
                          : RefreshIndicator(
                              onRefresh: () => _list(_path),
                              child: ListView.builder(
                                padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                                itemCount: _entries.length,
                                itemBuilder: (ctx, i) {
                                  final sorted = [..._entries]..sort((a, b) => a.isDir == b.isDir ? a.name.compareTo(b.name) : (a.isDir ? -1 : 1));
                                  return _entryTile(context, sorted[i]);
                                },
                              ),
                            ),
        ),
      ],
    );
  }

  Widget _entryTile(BuildContext context, FsEntry e, {bool absolute = false}) {
    final colors = context.colors;
    return ListTile(
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      leading: Icon(e.isDir ? Icons.folder_rounded : _fileIcon(e.name), size: 20, color: e.isDir ? colors.warning : colors.primary),
      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: colors.text, fontWeight: e.isDir ? FontWeight.w600 : FontWeight.w400)),
      subtitle: absolute ? Text(e.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 10.5, color: colors.textFaint)) : null,
      trailing: Icon(Icons.chevron_right_rounded, size: 17, color: colors.textFaint),
      onTap: () {
        if (e.isDir) {
          _search.clear();
          var dirPath = e.path;
          while (dirPath.length > 1 && dirPath.endsWith('/')) {
            dirPath = dirPath.substring(0, dirPath.length - 1);
          }
          _list(dirPath);
        } else {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => FileViewerPage(path: e.path)));
        }
      },
    );
  }

  Widget _diffTab(BuildContext context, HarvController c) {
    final colors = context.colors;
    final diffs = c.sessionDiffs;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(
            children: [
              Expanded(child: Text('Session changes · ${diffs.length} file${diffs.length == 1 ? '' : 's'}', style: TextStyle(fontSize: 12.5, color: colors.textMuted, fontWeight: FontWeight.w600))),
              IconButton(tooltip: _sideBySide ? 'Unified view' : 'Side-by-side view', icon: Icon(_sideBySide ? Icons.view_agenda_outlined : Icons.compare_arrows_rounded, size: 20, color: _sideBySide ? colors.primary : colors.textMuted), onPressed: () => setState(() => _sideBySide = !_sideBySide)),
            ],
          ),
        ),
        Expanded(
          child: diffs.isEmpty
              ? EmptyState(
                  icon: Icons.difference_outlined,
                  title: 'No changes in this session',
                  subtitle: 'File edits made by the agent appear here with unified or side-by-side diffs.',
                  action: OutlinedButton(onPressed: () => c.fetchSessionDiff(), child: const Text('Refresh')),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                  children: [
                    for (final d in diffs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Panel(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(d.file, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12, weight: FontWeight.w700))),
                                  Text('+${d.additions}', style: monoStyle(context, size: 11.5, color: colors.success, weight: FontWeight.w700)),
                                  const SizedBox(width: 5),
                                  Text('-${d.deletions}', style: monoStyle(context, size: 11.5, color: colors.danger, weight: FontWeight.w700)),
                                  const SizedBox(width: 6),
                                  Pill(label: d.status, color: colors.textMuted),
                                  IconButton(visualDensity: VisualDensity.compact, iconSize: 18, tooltip: 'Open full diff', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _DiffDetailPage(diff: d, title: d.file))), icon: const Icon(Icons.open_in_full_rounded)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              DiffView(patch: d.patch, sideBySide: _sideBySide),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _gitTab(BuildContext context, HarvController c) {
    final colors = context.colors;
    final vcs = c.vcsInfo;
    final flat = c.vcsDiffs.expand((d) => d.patch.isEmpty ? [d] : [d]).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
      children: [
        Panel(
          child: Row(
            children: [
              Icon(Icons.call_split_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${vcs.provider ?? 'git'} · ${vcs.branch.current ?? 'detached'}', style: monoStyle(context, size: 12.5, weight: FontWeight.w700)),
                    Text('default ${vcs.branch.defaultBranch ?? '—'} · ${c.vcsStatus.length} changed file${c.vcsStatus.length == 1 ? '' : 's'}', style: monoStyle(context, size: 11, color: colors.textMuted)),
                  ],
                ),
              ),
              IconButton(tooltip: 'Refresh git', icon: const Icon(Icons.refresh_rounded, size: 19), onPressed: () => c.fetchVcsDiff(_gitMode)),
            ],
          ),
        ),
        if (c.vcsStatus.isNotEmpty) ...[
          const SectionTitle('Working tree status'),
          for (final f in c.vcsStatus)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Pill(label: f.status, color: f.status.toLowerCase().contains('add') || f.status.toLowerCase().contains('untracked') ? colors.success : (f.status.toLowerCase().contains('delet') ? colors.danger : colors.warning)),
                  const SizedBox(width: 7),
                  Expanded(child: Text(f.file, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12))),
                  if (f.additions > 0) Text('+${f.additions} ', style: monoStyle(context, size: 11, color: colors.success)),
                  if (f.deletions > 0) Text('-${f.deletions}', style: monoStyle(context, size: 11, color: colors.danger)),
                ],
              ),
            ),
        ],
        const SectionTitle('Diff mode'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final m in const ['working', 'staged', 'branch'])
              ChoiceChip(
                label: Text(m),
                selected: _gitMode == m,
                onSelected: (_) {
                  setState(() => _gitMode = m);
                  c.fetchVcsDiff(m);
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (flat.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('No diff for "$_gitMode".', textAlign: TextAlign.center, style: TextStyle(color: colors.textMuted, fontSize: 13)))
        else
          for (final d in flat)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(d.file, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12, weight: FontWeight.w700))),
                        Text('+${d.additions}', style: monoStyle(context, size: 11.5, color: colors.success)),
                        const SizedBox(width: 5),
                        Text('-${d.deletions}', style: monoStyle(context, size: 11.5, color: colors.danger)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (d.patch.trim().isEmpty)
                      Text('Binary or empty diff', style: TextStyle(fontSize: 12, color: colors.textMuted))
                    else
                      DiffView(patch: d.patch, sideBySide: _sideBySide),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  IconData _fileIcon(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.md')) return Icons.article_outlined;
    if (n.endsWith('.dart') || n.endsWith('.py') || n.endsWith('.ts') || n.endsWith('.js') || n.endsWith('.sh')) return Icons.code_rounded;
    if (n.endsWith('.json') || n.endsWith('.yaml') || n.endsWith('.yml') || n.endsWith('.toml')) return Icons.data_object_rounded;
    if (n.endsWith('.png') || n.endsWith('.jpg') || n.endsWith('.webp')) return Icons.image_outlined;
    return Icons.description_outlined;
  }
}

class FileViewerPage extends StatefulWidget {
  final String path;
  const FileViewerPage({super.key, required this.path});
  @override
  State<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends State<FileViewerPage> {
  String? _text;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = AppScope.read(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = c.transport;
      final text = t == null ? '' : await t.readFs(widget.path, directory: c.workspace);
      if (!mounted) return;
      setState(() {
        _text = text;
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
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lines = (_text ?? '').split('\n');
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(widget.path.split('/').last, style: monoStyle(context, size: 14, weight: FontWeight.w700)),
        actions: [
          IconButton(tooltip: 'Copy path', icon: const Icon(Icons.link_rounded), onPressed: () => copyWithToast(context, widget.path, label: 'Path copied')),
          IconButton(tooltip: 'Copy content', icon: const Icon(Icons.copy_rounded), onPressed: _text == null ? null : () => copyWithToast(context, _text!, label: 'File copied')),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
              ? EmptyState(icon: Icons.file_present_outlined, title: 'Cannot read file', subtitle: _error, action: OutlinedButton(onPressed: _load, child: const Text('Retry')))
              : SingleChildScrollView(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < lines.length; i++)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 44, child: Text('${i + 1}', textAlign: TextAlign.right, style: monoStyle(context, size: 11, color: colors.textFaint))),
                              const SizedBox(width: 10),
                              SelectableText(lines[i], style: monoStyle(context, size: 12.5, height: 1.45)),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
    );
  }
}

class _DiffDetailPage extends StatefulWidget {
  final FileDiffInfo diff;
  final String title;
  const _DiffDetailPage({required this.diff, required this.title});
  @override
  State<_DiffDetailPage> createState() => _DiffDetailPageState();
}

class _DiffDetailPageState extends State<_DiffDetailPage> {
  bool _side = false;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(widget.title.split('/').last, style: monoStyle(context, size: 14, weight: FontWeight.w700)),
        actions: [
          IconButton(tooltip: _side ? 'Unified view' : 'Side-by-side view', icon: Icon(_side ? Icons.view_agenda_outlined : Icons.compare_arrows_rounded), onPressed: () => setState(() => _side = !_side)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              Expanded(child: SelectableText(widget.diff.file, style: monoStyle(context, size: 12, color: colors.textMuted))),
              Text('+${widget.diff.additions}', style: monoStyle(context, size: 12, color: colors.success, weight: FontWeight.w700)),
              const SizedBox(width: 6),
              Text('-${widget.diff.deletions}', style: monoStyle(context, size: 12, color: colors.danger, weight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          DiffView(patch: widget.diff.patch, sideBySide: _side),
        ],
      ),
    );
  }
}
