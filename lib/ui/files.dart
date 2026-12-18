import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
  bool _showHidden = false;
  int _listSeq = 0;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = AppScope.read(context);
      if (_tab == 0) _list('');
      if (_tab == 1) {
        c.fetchSessionDiff().then((_) {
          if (mounted &&
              widget.initialFile != null &&
              widget.initialFile!.isNotEmpty)
            _openDiffFor(widget.initialFile!);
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
    final match = c.sessionDiffs
        .where(
          (d) =>
              d.file == file ||
              file.endsWith('/${d.file}') ||
              d.file.endsWith('/$file'),
        )
        .toList();
    if (match.isEmpty) return;
    final d = match.first;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _DiffDetailPage(diff: d, title: d.file),
      ),
    );
  }

  Future<void> _list(String path) async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    final seq = ++_listSeq;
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
        if (!mounted || seq != _listSeq) return;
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

  String _currentAbsDir(HarvController c) {
    final base = c.workspace.endsWith('/')
        ? c.workspace.substring(0, c.workspace.length - 1)
        : c.workspace;
    if (_path.isEmpty) return base;
    if (_path.startsWith('/')) return _path;
    return '$base/$_path';
  }

  String _resolveRelPath(String entryPath) {
    if (_path.isEmpty || entryPath.startsWith('/')) return entryPath;
    if (entryPath.startsWith('$_path/')) return entryPath;
    return entryPath;
  }

  Future<void> _importFiles(HarvController c) async {
    final comp = c.companion;
    if (comp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pair the Desktop Companion (Desktop tab) to import files.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    try {
      final res = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: false,
      );
      if (res == null || res.files.isEmpty) return;
      var ok = 0;
      for (final f in res.files) {
        final bytes =
            f.bytes ??
            (f.path != null ? await File(f.path!).readAsBytes() : null);
        if (bytes == null) continue;
        final rel = _path.isEmpty ? f.name : '$_path/${f.name}';
        await comp.writeFile(
          rel,
          directory: c.workspace,
          content: base64Encode(bytes),
          encoding: 'base64',
        );
        ok++;
      }
      if (!mounted) return;
      if (ok > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Imported $ok file${ok == 1 ? '' : 's'}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _list(_path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _createFolder(HarvController c) async {
    final comp = c.companion;
    if (comp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pair the Desktop Companion (Desktop tab) to create folders.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final name = await promptTextDialog(
      context,
      title: 'New folder',
      hintText: 'folder_name',
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      final rel = _path.isEmpty ? name.trim() : '$_path/${name.trim()}';
      await comp.mkdir(rel, directory: c.workspace);
      await _list(_path);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Create folder failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _shareEntry(HarvController c, FsEntry e) async {
    final t = c.transport;
    if (t == null) return;
    try {
      final bytes = await t.readFsBytes(e.path, directory: c.workspace);
      final name = e.name.replaceAll(RegExp(r'[^\w.\-]+'), '_');
      final tmp = File(
        '${Directory.systemTemp.path}/harvis_${DateTime.now().millisecondsSinceEpoch}_$name',
      );
      await tmp.writeAsBytes(bytes);
      await c.services.shareFile(tmp.path, subject: e.name, text: e.path);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Share failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _deleteEntry(HarvController c, FsEntry e) async {
    final comp = c.companion;
    if (comp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pair the Desktop Companion (Desktop tab) to delete files.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Delete ${e.name}?',
      message: e.isDir
          ? 'This deletes the folder and its contents on the desktop.'
          : 'This deletes "${e.path}" on the desktop.',
      confirm: 'Delete',
      destructive: true,
    );
    if (ok != true) return;
    try {
      await comp.deletePath(_resolveRelPath(e.path), directory: c.workspace);
      await _list(_path);
    } catch (err) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete failed: $err'),
            behavior: SnackBarBehavior.floating,
          ),
        );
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
        title: Text(
          'Files',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: colors.text,
          ),
        ),
        actions: [
          if (_tab == 0) ...[
            IconButton(
              tooltip: 'Import file',
              icon: const Icon(Icons.upload_file_rounded, size: 20),
              onPressed: () => _importFiles(c),
            ),
            IconButton(
              tooltip: 'New folder',
              icon: const Icon(Icons.create_new_folder_outlined, size: 20),
              onPressed: () => _createFolder(c),
            ),
          ],
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              if (v == 'terminal') c.openTerminalInDirectory(_currentAbsDir(c));
              if (v == 'hidden') setState(() => _showHidden = !_showHidden);
              if (v == 'refresh') {
                if (_tab == 0) _list(_path);
                if (_tab == 1) c.fetchSessionDiff();
                if (_tab == 2) c.fetchVcsDiff(_gitMode);
              }
            },
            itemBuilder: (_) => [
              if (_tab == 0)
                const PopupMenuItem(
                  value: 'terminal',
                  child: Row(
                    children: [
                      Icon(Icons.terminal_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Open terminal here'),
                    ],
                  ),
                ),
              if (_tab == 0)
                CheckedPopupMenuItem(
                  value: 'hidden',
                  checked: _showHidden,
                  child: const Text('Show hidden files'),
                ),
              const PopupMenuItem(
                value: 'refresh',
                child: Row(
                  children: [
                    Icon(Icons.refresh_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Refresh'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  _seg('Files', 0, Icons.folder_outlined),
                  _seg('Changes', 1, Icons.difference_outlined),
                  _seg('Git', 2, Icons.call_split_rounded),
                ],
              ),
            ),
          ),
          Expanded(
            child: _tab == 0
                ? _filesTab(context, c)
                : (_tab == 1 ? _diffTab(context, c) : _gitTab(context, c)),
          ),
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
          decoration: BoxDecoration(
            color: on ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: on ? colors.primary : colors.textMuted,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: on ? colors.text : colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<FsEntry> get _visibleEntries {
    final list = _showHidden
        ? _entries
        : _entries.where((e) => !e.name.startsWith('.')).toList();
    return [...list]..sort(
      (a, b) =>
          a.isDir == b.isDir ? a.name.compareTo(b.name) : (a.isDir ? -1 : 1),
    );
  }

  void _toggleSelected(String path) {
    setState(() {
      if (!_selected.remove(path)) _selected.add(path);
    });
  }

  void _openSelected() {
    final paths = _selected.toList()..sort();
    setState(() => _selected.clear());
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FileViewerPage(path: paths.first, paths: paths),
      ),
    );
  }

  Widget _filesTab(BuildContext context, HarvController c) {
    final colors = context.colors;
    final parts = _path.split('/').where((p) => p.isNotEmpty).toList();
    final searching = _search.text.trim().isNotEmpty;
    final shownFind = _showHidden
        ? _findResults
        : _findResults.where((e) => !e.name.startsWith('.')).toList();
    final shown = _visibleEntries;
    final Widget content;
    if (_loading) {
      content = const Center(child: CircularProgressIndicator(strokeWidth: 2));
    } else if (_error != null) {
      content = EmptyState(
        icon: Icons.folder_off_outlined,
        title: 'Cannot list files',
        subtitle: _error,
        action: OutlinedButton(
          onPressed: () => _list(_path),
          child: const Text('Retry'),
        ),
      );
    } else if (searching) {
      content = _searching && shownFind.isEmpty
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : shownFind.isEmpty
          ? EmptyState(
              icon: Icons.search_off_rounded,
              title: 'No files match',
              subtitle: 'Try another name fragment.',
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              itemCount: shownFind.length,
              itemBuilder: (ctx, i) =>
                  _entryTile(context, shownFind[i], absolute: true),
            );
    } else if (shown.isEmpty) {
      content = EmptyState(
        icon: Icons.folder_open_rounded,
        title: 'Empty folder',
        subtitle: _path.isEmpty
            ? c.workspace
            : '$_path has no visible files.${_showHidden ? '' : ' Hidden files are off.'}',
      );
    } else {
      content = RefreshIndicator(
        onRefresh: () => _list(_path),
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          itemCount: shown.length,
          itemBuilder: (ctx, i) => _entryTile(context, shown[i]),
        ),
      );
    }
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
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16),
                      onPressed: () {
                        _search.clear();
                        _find('');
                        setState(() {});
                      },
                    ),
            ),
            onChanged: (v) {
              setState(() {});
              _find(v);
            },
          ),
        ),
        if (!searching)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  InkWell(
                    onTap: () => _list(''),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        c.workspace.split('/').last,
                        style: monoStyle(
                          context,
                          size: 12,
                          color: colors.primary,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  for (var i = 0; i < parts.length; i++) ...[
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: colors.textFaint,
                    ),
                    InkWell(
                      onTap: () => _list(parts.sublist(0, i + 1).join('/')),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Text(
                          parts[i],
                          style: monoStyle(
                            context,
                            size: 12,
                            color: i == parts.length - 1
                                ? colors.text
                                : colors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Expanded(child: content),
        if (_selected.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_selected.length} selected',
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selected.clear()),
                    child: const Text('Clear'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: _openSelected,
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text('Open ${_selected.length}'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _entryTile(BuildContext context, FsEntry e, {bool absolute = false}) {
    final c = AppScope.read(context);
    final colors = context.colors;
    return ListTile(
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      leading: _selected.contains(e.path)
          ? Icon(Icons.check_circle_rounded, size: 20, color: colors.primary)
          : Icon(
              e.isDir ? Icons.folder_rounded : _fileIcon(e.name),
              size: 20,
              color: e.isDir ? colors.warning : colors.primary,
            ),
      title: Text(
        e.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13.5,
          color: colors.text,
          fontWeight: e.isDir ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: absolute
          ? Text(
              e.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: monoStyle(context, size: 10.5, color: colors.textFaint),
            )
          : null,
      trailing: PopupMenuButton<String>(
        icon: Icon(Icons.more_vert_rounded, size: 18, color: colors.textFaint),
        onSelected: (v) async {
          if (v == 'open') {
            if (e.isDir) {
              _search.clear();
              _list(e.path.replaceAll(RegExp(r'/+$'), ''));
            } else {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => FileViewerPage(path: e.path)),
              );
            }
          } else if (v == 'edit') {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    FileViewerPage(path: e.path, startEditing: true),
              ),
            );
          } else if (v == 'share') {
            await _shareEntry(c, e);
          } else if (v == 'terminal') {
            final dir = e.isDir
                ? e.path
                : (e.path.contains('/')
                      ? e.path.substring(0, e.path.lastIndexOf('/'))
                      : '');
            final base = c.workspace.endsWith('/')
                ? c.workspace.substring(0, c.workspace.length - 1)
                : c.workspace;
            final abs = dir.isEmpty
                ? base
                : (dir.startsWith('/') ? dir : '$base/$dir');
            c.openTerminalInDirectory(abs);
          } else if (v == 'delete') {
            await _deleteEntry(c, e);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'open',
            child: Text(e.isDir ? 'Open folder' : 'View file'),
          ),
          if (!e.isDir)
            const PopupMenuItem(value: 'edit', child: Text('Edit & save')),
          if (!e.isDir)
            const PopupMenuItem(value: 'share', child: Text('Share file')),
          const PopupMenuItem(
            value: 'terminal',
            child: Text('Open Terminal here'),
          ),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
      onLongPress: e.isDir ? null : () => _toggleSelected(e.path),
      onTap: () {
        if (_selected.isNotEmpty && !e.isDir) {
          _toggleSelected(e.path);
          return;
        }
        if (e.isDir) {
          _search.clear();
          var dirPath = e.path;
          while (dirPath.length > 1 && dirPath.endsWith('/')) {
            dirPath = dirPath.substring(0, dirPath.length - 1);
          }
          _list(dirPath);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => FileViewerPage(path: e.path)),
          );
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
              Expanded(
                child: Text(
                  'Session changes · ${diffs.length} file${diffs.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: _sideBySide ? 'Unified view' : 'Side-by-side view',
                icon: Icon(
                  _sideBySide
                      ? Icons.view_agenda_outlined
                      : Icons.compare_arrows_rounded,
                  size: 20,
                  color: _sideBySide ? colors.primary : colors.textMuted,
                ),
                onPressed: () => setState(() => _sideBySide = !_sideBySide),
              ),
            ],
          ),
        ),
        Expanded(
          child: diffs.isEmpty
              ? EmptyState(
                  icon: Icons.difference_outlined,
                  title: 'No changes in this session',
                  subtitle: 'File edits made by the agent appear here with unified or side-by-side diffs.',
                  action: OutlinedButton(
                    onPressed: () => c.fetchSessionDiff(),
                    child: const Text('Refresh'),
                  ),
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
                                  Expanded(
                                    child: Text(
                                      d.file,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: monoStyle(
                                        context,
                                        size: 12,
                                        weight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '+${d.additions}',
                                    style: monoStyle(
                                      context,
                                      size: 11.5,
                                      color: colors.success,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '-${d.deletions}',
                                    style: monoStyle(
                                      context,
                                      size: 11.5,
                                      color: colors.danger,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Pill(
                                    label: d.status,
                                    color: colors.textMuted,
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 18,
                                    tooltip: 'Open full diff',
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => _DiffDetailPage(
                                          diff: d,
                                          title: d.file,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.open_in_full_rounded,
                                    ),
                                  ),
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
                    Text(
                      '${vcs.provider ?? 'git'} · ${vcs.branch.current ?? 'detached'}',
                      style: monoStyle(
                        context,
                        size: 12.5,
                        weight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'default ${vcs.branch.defaultBranch ?? '—'} · ${c.vcsStatus.length} changed file${c.vcsStatus.length == 1 ? '' : 's'}',
                      style: monoStyle(
                        context,
                        size: 11,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh git',
                icon: const Icon(Icons.refresh_rounded, size: 19),
                onPressed: () => c.fetchVcsDiff(_gitMode),
              ),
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
                  Pill(
                    label: f.status,
                    color:
                        f.status.toLowerCase().contains('add') ||
                            f.status.toLowerCase().contains('untracked')
                        ? colors.success
                        : (f.status.toLowerCase().contains('delet')
                              ? colors.danger
                              : colors.warning),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      f.file,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 12),
                    ),
                  ),
                  if (f.additions > 0)
                    Text(
                      '+${f.additions} ',
                      style: monoStyle(
                        context,
                        size: 11,
                        color: colors.success,
                      ),
                    ),
                  if (f.deletions > 0)
                    Text(
                      '-${f.deletions}',
                      style: monoStyle(context, size: 11, color: colors.danger),
                    ),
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
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'No diff for "$_gitMode".',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textMuted, fontSize: 13),
            ),
          )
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
                        Expanded(
                          child: Text(
                            d.file,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(
                              context,
                              size: 12,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '+${d.additions}',
                          style: monoStyle(
                            context,
                            size: 11.5,
                            color: colors.success,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '-${d.deletions}',
                          style: monoStyle(
                            context,
                            size: 11.5,
                            color: colors.danger,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (d.patch.trim().isEmpty)
                      Text(
                        'Binary or empty diff',
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      )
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
    if (n.endsWith('.dart') ||
        n.endsWith('.py') ||
        n.endsWith('.ts') ||
        n.endsWith('.js') ||
        n.endsWith('.sh'))
      return Icons.code_rounded;
    if (n.endsWith('.json') ||
        n.endsWith('.yaml') ||
        n.endsWith('.yml') ||
        n.endsWith('.toml'))
      return Icons.data_object_rounded;
    if (n.endsWith('.png') || n.endsWith('.jpg') || n.endsWith('.webp'))
      return Icons.image_outlined;
    return Icons.description_outlined;
  }
}

const _imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'wbmp'};
const _binaryExts = {
  'pdf',
  'zip',
  'gz',
  'tgz',
  'tar',
  'rar',
  '7z',
  'jar',
  'apk',
  'aab',
  'exe',
  'dll',
  'so',
  'dylib',
  'bin',
  'o',
  'a',
  'class',
  'pyc',
  'mp3',
  'mp4',
  'm4a',
  'mov',
  'wav',
  'ogg',
  'flac',
  'mkv',
  'avi',
  'webm',
  'heic',
  'tiff',
  'psd',
  'ttf',
  'otf',
  'woff',
  'woff2',
  'sqlite',
  'db',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
};
const _maxRenderedLine = 2000;

enum _ViewKind { text, image, binary }

class _Loaded {
  final Uint8List bytes;
  final _ViewKind kind;
  final String? text;
  const _Loaded(this.bytes, this.kind, this.text);
}

String _fmtBytes(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
  return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
}

_Loaded _classify(Uint8List bytes, String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (_imageExts.contains(ext)) return _Loaded(bytes, _ViewKind.image, null);
  if (bytes.length > 2 * 1024 * 1024) return _Loaded(bytes, _ViewKind.binary, null);
  if (_binaryExts.contains(ext) || bytes.contains(0))
    return _Loaded(bytes, _ViewKind.binary, null);
  try {
    return _Loaded(bytes, _ViewKind.text, utf8.decode(bytes));
  } on FormatException {
    return _Loaded(bytes, _ViewKind.binary, null);
  }
}

/// Opens one or more files. Text is rendered lazily, images are decoded from
/// raw bytes, and other formats show an info card with a share/open action.
class FileViewerPage extends StatefulWidget {
  final String path;
  final List<String>? paths;
  final bool startEditing;
  const FileViewerPage({
    super.key,
    required this.path,
    this.paths,
    this.startEditing = false,
  });
  @override
  State<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends State<FileViewerPage> {
  late final List<String> _paths =
      (widget.paths == null || widget.paths!.isEmpty)
      ? [widget.path]
      : widget.paths!;
  bool get _multi => _paths.length > 1;
  String get _curPath => _paths[_index];
  String get _curExt {
    final name = _curPath.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  bool get _isMarkdown => _curExt == 'md' || _curExt == 'markdown';
  bool get _isHtml => _curExt == 'html' || _curExt == 'htm';
  final Map<String, Future<_Loaded>> _loads = {};
  final Map<String, _Loaded> _ready = {};
  final PageController _pages = PageController();
  int _index = 0;
  late bool _editing = widget.startEditing && !_multi;
  bool _saving = false;
  bool _preview = true;
  final TextEditingController _editor = TextEditingController();
  String? _lastText;
  List<String> _lastLines = const [];
  int _lastMax = 0;

  @override
  void dispose() {
    _pages.dispose();
    _editor.dispose();
    super.dispose();
  }

  Future<_Loaded> _ensure(String path) {
    return _loads.putIfAbsent(path, () async {
      final c = AppScope.read(context);
      final t = c.transport;
      if (t == null) throw 'Not connected to the desktop';
      final raw = await t.readFsBytes(path, directory: c.workspace);
      final l = _classify(
        raw is Uint8List ? raw : Uint8List.fromList(raw),
        path.split('/').last,
      );
      _ready[path] = l;
      if (mounted) {
        if (widget.startEditing && l.text != null) _editor.text = l.text!;
        setState(() {});
      }
      return l;
    });
  }

  Future<void> _save() async {
    final c = AppScope.read(context);
    final comp = c.companion;
    if (comp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pair the Desktop Companion (Desktop tab) to save file edits.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final text = _editor.text;
      await comp.writeFile(
        _curPath,
        directory: c.workspace,
        content: text,
        encoding: 'utf-8',
      );
      if (!mounted) return;
      final l = _Loaded(
        Uint8List.fromList(utf8.encode(text)),
        _ViewKind.text,
        text,
      );
      _ready[_curPath] = l;
      _loads[_curPath] = Future.value(l);
      setState(() {
        _saving = false;
        _editing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved ${_curPath.split('/').last}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Save failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _share() async {
    final c = AppScope.read(context);
    try {
      final name = _curPath.split('/').last;
      final l = await _ensure(_curPath);
      final bytes = _editing
          ? Uint8List.fromList(utf8.encode(_editor.text))
          : l.bytes;
      final safe = name.replaceAll(RegExp(r'[^\w.\-]+'), '_');
      final tmp = File(
        '${Directory.systemTemp.path}/harvis_${DateTime.now().millisecondsSinceEpoch}_$safe',
      );
      await tmp.writeAsBytes(bytes);
      await c.services.shareFile(tmp.path, subject: name, text: _curPath);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Share failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.read(context);
    final colors = context.colors;
    final path = _curPath;
    final l = _ready[path];
    final isText = l?.kind == _ViewKind.text;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              path.split('/').last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: monoStyle(context, size: 14, weight: FontWeight.w700),
            ),
            if (_multi)
              Text(
                '${_index + 1} of ${_paths.length}',
                style: TextStyle(fontSize: 11, color: colors.textMuted),
              ),
          ],
        ),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'Save',
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.save_rounded, color: colors.primary),
              onPressed: _saving ? null : _save,
            ),
          if (isText && !_editing && (_isMarkdown || _isHtml))
            IconButton(
              tooltip: _preview ? 'Show source' : 'Show preview',
              icon: Icon(
                _preview ? Icons.code_rounded : Icons.article_outlined,
                color: _preview ? null : colors.primary,
              ),
              onPressed: () => setState(() => _preview = !_preview),
            ),
          if (!_multi && isText)
            IconButton(
              tooltip: _editing ? 'View mode' : 'Edit file',
              icon: Icon(
                _editing ? Icons.visibility_outlined : Icons.edit_outlined,
                color: _editing ? colors.primary : null,
              ),
              onPressed: () {
                if (!_editing && l?.text != null) _editor.text = l!.text!;
                setState(() => _editing = !_editing);
              },
            ),
          IconButton(
            tooltip: 'Share file',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: _share,
          ),
          IconButton(
            tooltip: 'Copy path',
            icon: const Icon(Icons.link_rounded),
            onPressed: () => copyWithToast(context, path, label: 'Path copied'),
          ),
          if (isText)
            IconButton(
              tooltip: 'Copy content',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () => copyWithToast(
                context,
                _editing ? _editor.text : l!.text!,
                label: 'File copied',
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_editing && !c.hasCompanion)
            Container(
              width: double.infinity,
              color: colors.warningSoft,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                'Desktop Companion not paired — connect it in Desktop tab to save changes.',
                style: TextStyle(fontSize: 12, color: colors.warning),
              ),
            ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _paths.length,
              physics: _editing ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (ctx, i) => _page(_paths[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _page(String path) {
    final colors = context.colors;
    final name = path.split('/').last;
    return FutureBuilder<_Loaded>(
      future: _ensure(path),
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }
        if (snap.hasError) {
          return EmptyState(
            icon: Icons.file_present_outlined,
            title: 'Cannot read file',
            subtitle: '${snap.error}',
            action: OutlinedButton(
              onPressed: () {
                _loads.remove(path);
                setState(() {});
              },
              child: const Text('Retry'),
            ),
          );
        }
        final l = snap.data!;
        switch (l.kind) {
          case _ViewKind.image:
            return InteractiveViewer(
              minScale: 0.5,
              maxScale: 6,
              child: Center(
                child: Image.memory(
                  l.bytes,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => Text(
                    'Cannot decode $name',
                    style: TextStyle(color: colors.textMuted),
                  ),
                ),
              ),
            );
          case _ViewKind.binary:
            return EmptyState(
              icon: Icons.insert_drive_file_outlined,
              title: name,
              subtitle:
                  '${_fmtBytes(l.bytes.length)} · no inline preview for this format',
              action: OutlinedButton.icon(
                onPressed: _share,
                icon: const Icon(Icons.ios_share_rounded, size: 16),
                label: const Text('Open in another app'),
              ),
            );
          case _ViewKind.text:
            if (_editing && path == _curPath) {
              return Padding(
                padding: const EdgeInsets.all(10),
                child: TextField(
                  controller: _editor,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: monoStyle(context, size: 12.5, height: 1.45),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    filled: false,
                  ),
                ),
              );
            }
            final body = l.text ?? '';
            if (_preview && !_editing && path == _curPath) {
              if (_isMarkdown) {
                return Markdown(
                  data: body,
                  selectable: true,
                  padding: const EdgeInsets.all(12),
                );
              }
              if (_isHtml) return _HtmlPreview(html: body);
            }
            return _textView(context, body);
        }
      },
    );
  }

  Widget _textView(BuildContext context, String text) {
    final colors = context.colors;
    if (!identical(text, _lastText)) {
      _lastText = text;
      _lastLines = text.split('\n');
      _lastMax = 0;
      for (final line in _lastLines) {
        if (line.length > _lastMax) _lastMax = line.length;
      }
    }
    final lines = _lastLines;
    var maxLen = _lastMax;
    if (maxLen > _maxRenderedLine) maxLen = _maxRenderedLine;
    // Fixed content width keeps long lines scrollable instead of wrapping or overflowing.
    final width = 54 + 10 + maxLen * 8.0 + 20;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: width,
        child: ListView.builder(
          padding: const EdgeInsets.all(10),
          itemCount: lines.length,
          itemBuilder: (ctx, i) {
            var line = lines[i];
            if (line.length > _maxRenderedLine)
              line = '${line.substring(0, _maxRenderedLine)} …';
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    '${i + 1}',
                    textAlign: TextAlign.right,
                    style: monoStyle(ctx, size: 11, color: colors.textFaint),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: width - 54 - 20,
                  child: SelectableText(
                    line,
                    style: monoStyle(ctx, size: 12.5, height: 1.45),
                  ),
                ),
              ],
            );
          },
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
        title: Text(
          widget.title.split('/').last,
          style: monoStyle(context, size: 14, weight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: _side ? 'Unified view' : 'Side-by-side view',
            icon: Icon(
              _side ? Icons.view_agenda_outlined : Icons.compare_arrows_rounded,
            ),
            onPressed: () => setState(() => _side = !_side),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  widget.diff.file,
                  style: monoStyle(context, size: 12, color: colors.textMuted),
                ),
              ),
              Text(
                '+${widget.diff.additions}',
                style: monoStyle(
                  context,
                  size: 12,
                  color: colors.success,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '-${widget.diff.deletions}',
                style: monoStyle(
                  context,
                  size: 12,
                  color: colors.danger,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DiffView(patch: widget.diff.patch, sideBySide: _side),
        ],
      ),
    );
  }
}

/// Renders an HTML file inside a WebView. Loaded from memory, so nothing is
/// fetched from the file's own path.
class _HtmlPreview extends StatefulWidget {
  final String html;
  const _HtmlPreview({required this.html});
  @override
  State<_HtmlPreview> createState() => _HtmlPreviewState();
}

class _HtmlPreviewState extends State<_HtmlPreview> {
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(Colors.transparent)
    ..loadHtmlString(widget.html);

  @override
  void didUpdateWidget(covariant _HtmlPreview old) {
    super.didUpdateWidget(old);
    if (old.html != widget.html) _web.loadHtmlString(widget.html);
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _web);
}
