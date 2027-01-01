import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/updater.dart';
import '../state/controller.dart';
import 'chat.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int? _latencyMs;
  bool _pinging = false;

  Future<void> _ping() async {
    final c = AppScope.read(context);
    final t = c.transport;
    if (t == null) return;
    setState(() => _pinging = true);
    final sw = Stopwatch()..start();
    try {
      await t.info();
      sw.stop();
      if (mounted) setState(() => _latencyMs = sw.elapsedMilliseconds);
    } catch (_) {
      if (mounted) setState(() => _latencyMs = -1);
    }
    if (mounted) setState(() => _pinging = false);
  }

  Future<void> _clearCache() async {
    final c = AppScope.read(context);
    final ok = await confirmDialog(context, title: 'Clear cached sessions?', message: 'Removes cached sessions and transcripts on this phone. Drafts, pins and settings are kept. Offline read-only mode will have nothing to show until the next sync.', confirm: 'Clear cache', destructive: true);
    if (ok != true) return;
    final p = c.profile;
    final keys = <String>[
      if (p != null) 'harvis.cache.sessions.${p.id}',
      if (p != null) 'harvis.cache.active.${p.id}',
      if (c.activeSessionId != null) 'harvis.cache.msgs.${c.activeSessionId}',
    ];
    await c.settings.clearCache(keys);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cache cleared'), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _pickQuietTime(bool start) async {
    final c = AppScope.read(context);
    final s = c.settings;
    final initial = start ? s.quietStartMin : s.quietEndMin;
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60));
    if (picked == null) return;
    final mins = picked.hour * 60 + picked.minute;
    if (start) {
      s.setQuietRange(mins, s.quietEndMin);
    } else {
      s.setQuietRange(s.quietStartMin, mins);
    }
  }

  String _fmtMin(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final s = c.settings;
    final colors = context.colors;
    final p = c.profile;
    final stats = c.stats;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final sections = <Widget>[
      const SectionTitle('Appearance'),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Theme', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in HarvisThemeId.values) _themeCard(context, t, s.theme == t),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Text('Text size', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text))),
                Text('${(s.textScale * 100).round()}%', style: monoStyle(context, size: 12, color: colors.primary, weight: FontWeight.w700)),
              ],
            ),
            Slider(
              value: s.textScale.clamp(0.85, 1.40),
              min: 0.85,
              max: 1.40,
              divisions: 11,
              label: '${(s.textScale * 100).round()}%',
              onChanged: s.setTextScale,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in const <(String, double)>[
                  ('S · 85%', 0.85),
                  ('M · 100%', 1.0),
                  ('L · 120%', 1.2),
                  ('XL · 140%', 1.4),
                ])
                  ChoiceChip(
                    label: Text(preset.$1, style: const TextStyle(fontSize: 11.5)),
                    selected: (s.textScale - preset.$2).abs() < 0.03,
                    onSelected: (_) => s.setTextScale(preset.$2),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _LiveAppearancePreview(colors: colors, textScale: s.textScale),
            const SizedBox(height: 6),
            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Reduce motion', style: TextStyle(fontSize: 13.5)), subtitle: Text('Fewer animated transitions', style: TextStyle(fontSize: 12, color: colors.textMuted)), value: s.reduceMotion, onChanged: s.setReduceMotion),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Work view', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Detailed shows full previews. Compact shows shorter previews.', style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3)),
              trailing: SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: 'detailed', label: Text('Detailed', style: TextStyle(fontSize: 11.5))),
                  ButtonSegment(value: 'compact', label: Text('Compact', style: TextStyle(fontSize: 11.5))),
                ],
                selected: {s.chatDensity},
                onSelectionChanged: (v) => s.setChatDensity(v.first),
              ),
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Show thoughts', style: TextStyle(fontSize: 13.5)), subtitle: Text('Show model thinking in the work timeline', style: TextStyle(fontSize: 12, color: colors.textMuted)), value: s.showThoughts, onChanged: s.setShowThoughts),
          ],
        ),
      ),
      const SectionTitle('Composer & feedback'),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Haptic feedback', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Vibrate on approvals and turn completion', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              value: s.haptics,
              onChanged: (v) {
                s.setHaptics(v);
                if (v) c.services.haptic();
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Default delivery', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Steer interrupts after the current step. Queue waits for the turn to finish.', style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3)),
              trailing: SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [ButtonSegment(value: 'steer', label: Text('Steer', style: TextStyle(fontSize: 11.5))), ButtonSegment(value: 'queue', label: Text('Queue', style: TextStyle(fontSize: 11.5)))],
                selected: {s.defaultDelivery},
                onSelectionChanged: (v) => s.setDelivery(v.first),
              ),
            ),
            const Divider(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Keyboard input', style: TextStyle(fontSize: 13.5)),
              subtitle: Text(
                s.useBuiltinKeyboard
                    ? 'Built-in HARVIS keyboard (instant, zero IME resize lag)'
                    : 'System Android keyboard',
                style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3),
              ),
              trailing: SegmentedButton<bool>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: false, label: Text('Android', style: TextStyle(fontSize: 11.5))),
                  ButtonSegment(value: true, label: Text('Built-in', style: TextStyle(fontSize: 11.5))),
                ],
                selected: {s.useBuiltinKeyboard},
                onSelectionChanged: (v) => s.setUseBuiltinKeyboard(v.first),
              ),
            ),
            const Divider(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Default terminal shell', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Shell started for new tabs in Terminal', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              trailing: DropdownButton<String>(
                value: const ['fish', 'bash', 'zsh', 'default'].contains(s.preferredShell) ? s.preferredShell : 'fish',
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 'fish', child: Text('fish')),
                  DropdownMenuItem(value: 'bash', child: Text('bash')),
                  DropdownMenuItem(value: 'zsh', child: Text('zsh')),
                  DropdownMenuItem(value: 'default', child: Text('default')),
                ],
                onChanged: (v) {
                  if (v != null) s.setPreferredShell(v);
                },
              ),
            ),
          ],
        ),
      ),
      const SectionTitle('Notifications & voice'),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Notifications', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Approvals, questions and finished turns', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              value: s.notificationsEnabled,
              onChanged: (v) async {
                s.setNotificationsEnabled(v);
                if (v) {
                  final granted = await c.services.requestNotifications();
                  if (!granted && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notification permission was not granted'), behavior: SnackBarBehavior.floating));
                  }
                }
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Desktop media controls', style: TextStyle(fontSize: 13.5)),
              subtitle: Text(
                c.hasCompanion
                    ? 'While the app is in the background and the desktop is playing, show a notification with previous, play/pause and next'
                    : 'Pair a Desktop Companion first, then turn this on',
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
              value: s.mediaNotification,
              onChanged: (v) async {
                if (v) {
                  final granted = await c.services.requestNotifications();
                  if (!granted && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notification permission was not granted'), behavior: SnackBarBehavior.floating));
                    return;
                  }
                }
                s.setMediaNotification(v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Quiet hours', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Mute notifications from ${_fmtMin(s.quietStartMin)} to ${_fmtMin(s.quietEndMin)}', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              value: s.quietHours,
              onChanged: s.setQuietHours,
            ),
            if (s.quietHours)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(child: OutlinedButton(onPressed: () => _pickQuietTime(true), child: Text('Start ${_fmtMin(s.quietStartMin)}'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => _pickQuietTime(false), child: Text('End ${_fmtMin(s.quietEndMin)}'))),
                  ],
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Read replies aloud (TTS)', style: TextStyle(fontSize: 13.5)),
              subtitle: Text('Automatically speak the assistant text when a turn finishes', style: TextStyle(fontSize: 12, color: colors.textMuted)),
              value: s.autoPlayTts,
              onChanged: s.setAutoPlayTts,
            ),
            const Divider(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Voice engine', style: TextStyle(fontSize: 13.5)),
              subtitle: Text(
                s.ttsEngine == 'elevenlabs'
                    ? 'ElevenLabs eleven_v3 (supports [audio tags], falls back to Android TTS)'
                    : 'Android system TTS',
                style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3),
              ),
              trailing: SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: 'elevenlabs', label: Text('Eleven v3', style: TextStyle(fontSize: 11.5))),
                  ButtonSegment(value: 'android', label: Text('Android', style: TextStyle(fontSize: 11.5))),
                ],
                selected: {s.ttsEngine},
                onSelectionChanged: (v) => s.setTtsEngine(v.first),
              ),
            ),
            if (s.ttsEngine == 'elevenlabs') _ElevenLabsConfigCard(controller: c),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () async {
                      final strictEleven = c.settings.ttsEngine == 'elevenlabs';
                      final ok = await c.speakText(
                        strictEleven
                            ? '[calm] HARVIS ElevenLabs v3 voice is ready.'
                            : 'HARVIS voice output is ready.',
                        allowFallback: !strictEleven,
                      );
                      if (!ok && context.mounted) {
                        final err = c.services.lastTtsError ?? 'ElevenLabs TTS failed.';
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(err), behavior: SnackBarBehavior.floating),
                        );
                      }
                    },
                    icon: const Icon(Icons.volume_up_rounded, size: 16),
                    label: const Text('Test voice'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => c.services.stopSpeaking(),
                    icon: const Icon(Icons.stop_rounded, size: 16),
                    label: const Text('Stop speaking'),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _openAudioTagsSheet(context, c),
                    icon: const Icon(Icons.graphic_eq_rounded, size: 16),
                    label: const Text('v3 Audio Tags'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () async {
                      await c.services.requestNotifications();
                      c.notifyUser('HARVIS notification test', 'Android notifications are enabled and active.');
                    },
                    icon: const Icon(Icons.notifications_active_outlined, size: 16),
                    label: const Text('Test notif'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SectionTitle('Desktops & pairing'),
      Panel(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final prof in c.profiles)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(prof.isSandbox ? Icons.science_outlined : (prof.fingerprint != null ? Icons.verified_user_outlined : Icons.computer_rounded), size: 20, color: prof.id == p?.id ? colors.primary : colors.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(child: Text(prof.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text))),
                              if (prof.id == p?.id) Padding(padding: const EdgeInsets.only(left: 6), child: Pill(label: 'active', color: colors.primary)),
                              if (prof.isSandbox) Padding(padding: const EdgeInsets.only(left: 4), child: Pill(label: 'sandbox', color: colors.secondary)),
                            ],
                          ),
                          Text(prof.isSandbox ? 'Local in-memory simulator' : prof.baseUrl, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: colors.textMuted)),
                        ],
                      ),
                    ),
                    if (prof.id != p?.id) TextButton(onPressed: () => c.switchProfile(prof.id), child: const Text('Use', style: TextStyle(fontSize: 12))),
                    PopupMenuButton<String>(
                      iconSize: 19,
                      tooltip: 'Desktop actions',
                      onSelected: (v) async {
                        if (v == 'rename') {
                          final name = await promptTextDialog(context, title: 'Rename desktop', initialValue: prof.name);
                          if (name != null && name.trim().isNotEmpty) await c.renameProfile(prof.id, name.trim());
                        } else if (v == 'remove') {
                          final ok = await confirmDialog(context, title: 'Remove ${prof.name}?', message: 'Removes this desktop and its stored token from the phone. The desktop itself is not changed.', confirm: 'Remove', destructive: true);
                          if (ok == true) await c.removeProfile(prof.id);
                        }
                      },
                      itemBuilder: (_) => const [PopupMenuItem(value: 'rename', child: Text('Rename')), PopupMenuItem(value: 'remove', child: Text('Remove')),
                      ],
                    ),
                  ],
                ),
              ),
            const Divider(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(onPressed: () => showChangeWorkspaceSheet(context), icon: const Icon(Icons.folder_open_rounded, size: 16), label: const Text('Workspace', style: TextStyle(fontSize: 12.5))),
                OutlinedButton.icon(onPressed: () => showNewSessionSheet(context), icon: const Icon(Icons.add_comment_outlined, size: 16), label: const Text('New session', style: TextStyle(fontSize: 12.5))),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await confirmDialog(context, title: 'Pair another desktop?', message: 'Go back to the pairing screen. Saved desktops stay on the phone and can be selected again.', confirm: 'Go to pairing');
                    if (ok == true) await c.signOutToPairing();
                  },
                  icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                  label: const Text('Pair desktop', style: TextStyle(fontSize: 12.5)),
                ),
                OutlinedButton.icon(onPressed: () => _clearCache(), icon: const Icon(Icons.cleaning_services_outlined, size: 16), label: const Text('Clear cache', style: TextStyle(fontSize: 12.5))),
              ],
            ),
          ],
        ),
      ),
      const SectionTitle('Notifications feed'),
      Panel(
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
        child: Row(
          children: [
            Icon(Icons.notifications_none_rounded, size: 19, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text('${c.notifications.length} recent · ${c.unreadNotifications} unread', style: TextStyle(fontSize: 13, color: colors.text))),
            TextButton(onPressed: () => showNotificationsSheet(context), child: const Text('Open')),
          ],
        ),
      ),
      if (stats != null) ...[
        const SectionTitle('Usage'),
        _StatsPanel(stats: stats),
      ],
      const SectionTitle('Catalog'),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('MCP servers', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.text)),
            const SizedBox(height: 4),
            if (c.mcpServers.isEmpty) Text('No MCP servers configured on the desktop.', style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
            for (final m in c.mcpServers)
              Row(
                children: [
                  Icon(Icons.hub_outlined, size: 17, color: m.isConnected ? colors.success : colors.textMuted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.text)),
                        Text('${m.status}${m.error == null ? '' : ' · ${m.error}'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: m.isConnected ? colors.textMuted : colors.danger)),
                      ],
                    ),
                  ),
                  Switch(value: m.isConnected, onChanged: c.phase == ConnectionPhase.ready ? (v) => c.toggleMcp(m.name, v) : null),
                ],
              ),
            const Divider(height: 14),
            Text('Agents (${c.agents.length})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.text)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in c.agents) Pill(label: a.id, icon: a.mode == 'subagent' ? Icons.account_tree_outlined : Icons.smart_toy_outlined, color: a.mode == 'subagent' ? colors.secondary : colors.primary),
              ],
            ),
            const SizedBox(height: 10),
            Text('Models (${c.models.length})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.text)),
            const SizedBox(height: 5),
            for (final m in c.models)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    Icon(Icons.memory_rounded, size: 14, color: colors.textMuted),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${m.providerID}/${m.id}', maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: colors.textMuted))),
                    Text(m.contextLimit > 0 ? '${(m.contextLimit / 1000).toStringAsFixed(0)}k' : '—', style: monoStyle(context, size: 11, color: colors.textFaint)),
                  ],
                ),
              ),
            if (c.skills.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Skills (${c.skills.length})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.text)),
              const SizedBox(height: 5),
              for (final sk in c.skills)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.auto_awesome_outlined, size: 14, color: colors.secondary),
                      const SizedBox(width: 6),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(sk.name.isEmpty ? sk.id : sk.name, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.text)), if (sk.description.isNotEmpty) Text(sk.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: colors.textMuted))])),
                    ],
                  ),
                ),
            ],
            if (c.commands.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final cmd in c.commands) Pill(label: '/${cmd.name}', color: colors.textMuted)]),
            ],
          ],
        ),
      ),
      const SectionTitle('Plans, rules & worktrees'),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            ListTile(dense: true, leading: Icon(Icons.description_outlined, color: colors.secondary, size: 20), title: const Text('Plan files', style: TextStyle(fontSize: 13.5)), subtitle: Text('.harvis/plans/*.md · approve, revise or cancel', style: TextStyle(fontSize: 12, color: colors.textMuted)), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => showPlansSheet(context)),
            ListTile(dense: true, leading: Icon(Icons.rule_rounded, color: colors.primary, size: 20), title: const Text('Saved permissions', style: TextStyle(fontSize: 13.5)), subtitle: Text('Always-allow rules on the desktop', style: TextStyle(fontSize: 12, color: colors.textMuted)), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => showSavedPermissionsSheet(context)),
            ListTile(dense: true, leading: Icon(Icons.account_tree_outlined, color: colors.primary, size: 20), title: const Text('Worktrees', style: TextStyle(fontSize: 13.5)), subtitle: Text('Git worktrees for the active project', style: TextStyle(fontSize: 12, color: colors.textMuted)), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => showWorktreesSheet(context)),
            ListTile(dense: true, leading: Icon(Icons.archive_outlined, color: colors.textMuted, size: 20), title: const Text('Archived sessions', style: TextStyle(fontSize: 13.5)), subtitle: Text('${c.archivedSessions.length} archived', style: TextStyle(fontSize: 12, color: colors.textMuted)), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => showArchivedSheet(context)),
          ],
        ),
      ),
      const SectionTitle('Diagnostics'),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _kv(context, 'Phase', c.phase.name),
            _kv(context, 'Server', c.serverInfo == null ? '—' : '${c.serverInfo!.version} · pid ${c.serverInfo!.pid} · ${c.serverInfo!.hostname}'),
            _kv(context, 'URL', p?.baseUrl ?? 'not paired'),
            _kv(context, 'Mode', c.isSandbox ? 'Sandbox simulator' : 'Real desktop'),
            _kv(context, 'Event stream', c.eventConnected ? 'connected' : 'disconnected (retries: ${c.reconnectAttempt})'),
            _kv(context, 'TLS pin', p?.fingerprint ?? 'not pinned (http)'),
            _kv(context, 'Workspace', c.workspace),
            _kv(context, 'Companion', c.hasCompanion ? (p?.companionUrl ?? 'connected') : 'not paired'),
            if (c.lastError != null) _kv(context, 'Last error', c.lastError!),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(onPressed: _pinging ? null : _ping, icon: Icon(Icons.network_ping_rounded, size: 16), label: Text(_pinging ? 'Pinging…' : (_latencyMs == null ? 'Ping server' : (_latencyMs! < 0 ? 'Ping failed' : 'Pong ${_latencyMs}ms')), style: const TextStyle(fontSize: 12.5))),
                OutlinedButton.icon(onPressed: () => c.catchUpSync(), icon: const Icon(Icons.sync_rounded, size: 16), label: const Text('Force catch-up sync', style: TextStyle(fontSize: 12.5))),
                OutlinedButton.icon(onPressed: () => c.retryConnection(), icon: const Icon(Icons.sync_rounded, size: 16), label: const Text('Reconnect', style: TextStyle(fontSize: 12.5))),
                OutlinedButton.icon(
                  onPressed: () {
                    copyWithToast(context, 'phase=${c.phase.name}\nurl=${p?.baseUrl}\nserver=${c.serverInfo?.version}\nevents=${c.eventConnected}\npin=${p?.fingerprint}\nworkspace=${c.workspace}\nerror=${c.lastError}', label: 'Diagnostics copied');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy diagnostics', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      const _AppVersionPanel(),
      const SizedBox(height: 10),
      Center(child: Text('HARVIS Mobile v$kHarvisVersion · protocol opencode-mobile/1', style: monoStyle(context, size: 10.5, color: colors.textFaint))),
      const SizedBox(height: 8),
    ];
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text('Settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text)),
        actions: [
          if (c.isSandbox) Padding(padding: const EdgeInsets.only(right: 12), child: Center(child: Pill(label: 'Sandbox', color: colors.secondary, icon: Icons.science_outlined))),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(wide ? 24 : 12, 0, wide ? 24 : 12, 24),
        children: [
          if (wide)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: sections),
              ),
            )
          else
            ...sections,
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 108, child: Text(k, style: TextStyle(fontSize: 12, color: colors.textMuted))),
          Expanded(child: SelectableText(v, style: monoStyle(context, size: 11.5, color: colors.text))),
        ],
      ),
    );
  }

  Widget _themeCard(BuildContext context, HarvisThemeId id, bool selected) {
    final active = context.colors;
    final palette = HarvisColors.of(id);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => AppScope.read(context).settings.setTheme(id),
      child: Container(
        constraints: const BoxConstraints(minWidth: 100, maxWidth: 124),
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(color: palette.background, borderRadius: BorderRadius.circular(14), border: Border.all(color: selected ? active.primary : active.border, width: selected ? 2 : 1)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 12, height: 12, decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Container(width: 12, height: 12, decoration: BoxDecoration(color: palette.secondary, shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Container(width: 12, height: 12, decoration: BoxDecoration(color: palette.surfaceHigh, shape: BoxShape.circle)),
                const Spacer(),
                if (selected) Icon(Icons.check_circle_rounded, size: 14, color: active.primary),
              ],
            ),
            const SizedBox(height: 8),
            Container(height: 4, width: 54, decoration: BoxDecoration(color: palette.text.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 4),
            Container(height: 4, width: 36, decoration: BoxDecoration(color: palette.textMuted, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 8),
            Text(id.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: palette.text, height: 1.15)),
          ],
        ),
      ),
    );
  }
}

class _AppVersionPanel extends StatefulWidget {
  const _AppVersionPanel();
  @override
  State<_AppVersionPanel> createState() => _AppVersionPanelState();
}

class _AppVersionPanelState extends State<_AppVersionPanel> {
  bool _checking = false;
  String? _status;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status = null;
    });
    try {
      final info = await AppUpdater.checkForUpdate();
      if (!mounted) return;
      if (info.available) {
        setState(() {
          _checking = false;
          _status = 'Update available: v${info.latest}';
        });
        await AppUpdater.showUpdateDialog(context, info);
      } else {
        setState(() {
          _checking = false;
          _status = 'You are up to date (v${info.current}).';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _status = 'Check failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.system_update_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('HARVIS App & Updates', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: colors.text)),
                    Text('Version v$kHarvisVersion', style: monoStyle(context, size: 11.5, color: colors.textMuted)),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: _checking ? null : _check,
                child: Text(_checking ? 'Checking…' : 'Check for updates', style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_status != null) ...[
            const SizedBox(height: 6),
            Text(_status!, style: TextStyle(fontSize: 12, color: colors.textMuted)),
          ],
        ],
      ),
    );
  }
}

class _LiveAppearancePreview extends StatelessWidget {
  final HarvisColors colors;
  final double textScale;
  const _LiveAppearancePreview({required this.colors, required this.textScale});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'PREVIEW · ${(textScale * 100).round()}%',
            style: monoStyle(context, size: 10, color: colors.textFaint, weight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: colors.userBubble,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.userBubbleBorder),
              ),
              child: Text(
                'Check build status',
                style: TextStyle(fontSize: 12.5, color: colors.text),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '2 steps >',
            style: TextStyle(fontSize: 11.5, color: colors.textMuted, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          Text(
            'APK debug build passed across all 6 themes.',
            style: TextStyle(fontSize: 12.5, color: colors.text, height: 1.35),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.article_outlined, size: 16, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Sample card · README.md',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.text),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  final dynamic stats;
  const _StatsPanel({required this.stats});
  double _num(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = stats.tokens;
    final totalTokens = (tokens.input as int) + (tokens.output as int) + (tokens.reasoning as int);
    final activity = (stats.activity as List).cast<Map<String, dynamic>>();
    final models = (stats.models as List).cast<Map<String, dynamic>>();
    final recent = activity.length > 14 ? activity.sublist(activity.length - 14) : activity;
    final values = <double>[];
    final labels = <String>[];
    for (final a in recent) {
      double v = 0;
      String label = '';
      a.forEach((k, val) {
        if (val is num && v == 0 && k.toLowerCase() != 'timestamp' && k.toLowerCase() != 'time' && k.toLowerCase() != 'epoch') v = val.toDouble();
        if (val is String && label.isEmpty && k.toLowerCase().contains('date') || (val is String && label.isEmpty && k.toLowerCase().contains('day'))) label = val;
      });
      values.add(v);
      labels.add(label.isEmpty ? '${labels.length + 1}' : label.length >= 5 ? label.substring(label.length - 5) : label);
    }
    final maxV = values.isEmpty ? 0.0 : values.reduce((a, b) => a > b ? a : b);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _statTile(context, 'Sessions', '${stats.sessions}', Icons.forum_outlined, colors.primary)),
              Expanded(child: _statTile(context, 'Prompts', '${stats.prompts}', Icons.chat_bubble_outline_rounded, colors.secondary)),
              Expanded(child: _statTile(context, 'Steps', '${stats.steps}', Icons.format_list_numbered_rounded, colors.warning)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _statTile(context, 'Tokens', totalTokens >= 1000000 ? '${(totalTokens / 1000000).toStringAsFixed(1)}M' : '${(totalTokens / 1000).toStringAsFixed(1)}k', Icons.toll_outlined, colors.primary)),
              Expanded(child: _statTile(context, 'Tools', '${stats.toolSucceeded}/${stats.toolCalls}', Icons.build_outlined, colors.success)),
              Expanded(child: _statTile(context, 'Streak', '${stats.streak}d', Icons.local_fire_department_outlined, colors.danger)),
            ],
          ),
          if (values.isNotEmpty && maxV > 0) ...[
            const SizedBox(height: 12),
            Text('ACTIVITY', style: TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: colors.textFaint)),
            const SizedBox(height: 6),
            SizedBox(
              height: 76,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < values.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: 8 + (values[i] / maxV) * 48,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [colors.primary.withValues(alpha: 0.5), colors.primary]),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(labels[i], maxLines: 1, overflow: TextOverflow.clip, style: monoStyle(context, size: 8.5, color: colors.textFaint)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (models.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('MODELS', style: TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: colors.textFaint)),
            const SizedBox(height: 6),
            for (final m in models.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('${m['model'] ?? m['id'] ?? m['name'] ?? 'model'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: colors.text))),
                        Text('${m['sessions'] ?? m['count'] ?? ''}', style: monoStyle(context, size: 11, color: colors.textMuted)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(value: (maxV > 0 ? _num(m['tokens'] ?? m['count'] ?? m['sessions'] ?? 0) / (maxV == 0 ? 1 : (models.map((e) => _num(e['tokens'] ?? e['count'] ?? e['sessions'] ?? 0)).fold<double>(0, (a, b) => a > b ? a : b))) : 0).clamp(0.05, 1.0).toDouble(), minHeight: 5, backgroundColor: colors.surfaceHigh, color: colors.secondary),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _statTile(BuildContext context, String label, String value, IconData icon, Color color) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 11, color: colors.textMuted, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 3),
        Text(value, style: monoStyle(context, size: 15, weight: FontWeight.w700)),
      ],
    );
  }
}

class _ElevenLabsConfigCard extends StatefulWidget {
  final HarvController controller;
  const _ElevenLabsConfigCard({required this.controller});
  @override
  State<_ElevenLabsConfigCard> createState() => _ElevenLabsConfigCardState();
}

class _ElevenLabsConfigCardState extends State<_ElevenLabsConfigCard> {
  late final TextEditingController _apiKey = TextEditingController(text: widget.controller.services.elevenLabsApiKey);
  late final TextEditingController _voiceId = TextEditingController(text: widget.controller.settings.elevenLabsVoiceId);
  bool _obscure = true;
  bool _importing = false;
  Timer? _keySaveTimer;
  Timer? _voiceSaveTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncFromController);
  }

  @override
  void didUpdateWidget(covariant _ElevenLabsConfigCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFromController);
      widget.controller.addListener(_syncFromController);
    }
  }

  void _syncFromController() {
    if (!mounted) return;
    final storedKey = widget.controller.services.elevenLabsApiKey;
    if (_keySaveTimer == null && storedKey.isNotEmpty && _apiKey.text.trim().isEmpty) {
      _apiKey.text = storedKey;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromController);
    _keySaveTimer?.cancel();
    _voiceSaveTimer?.cancel();
    _apiKey.dispose();
    _voiceId.dispose();
    super.dispose();
  }

  void _scheduleSaveKey(String v) {
    _keySaveTimer?.cancel();
    _keySaveTimer = Timer(const Duration(milliseconds: 350), () {
      _keySaveTimer = null;
      widget.controller.setElevenLabsApiKey(v);
    });
  }

  void _scheduleSaveVoice(String v) {
    _voiceSaveTimer?.cancel();
    _voiceSaveTimer = Timer(const Duration(milliseconds: 350), () {
      _voiceSaveTimer = null;
      widget.controller.settings.setElevenLabsVoiceId(v);
    });
  }

  Future<void> _saveKeyNow({bool toast = false}) async {
    _keySaveTimer?.cancel();
    _keySaveTimer = null;
    await widget.controller.setElevenLabsApiKey(_apiKey.text);
    if (toast && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _apiKey.text.trim().isEmpty ? 'Cleared ElevenLabs API key' : 'Saved ElevenLabs API key',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _importFromTokens() async {
    setState(() => _importing = true);
    final res = await widget.controller.importElevenLabsKeyFromDesktop();
    if (!mounted) return;
    setState(() => _importing = false);
    if (res.ok && widget.controller.services.elevenLabsApiKey.isNotEmpty) {
      _apiKey.text = widget.controller.services.elevenLabsApiKey;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    final hasUiKey = c.services.elevenLabsApiKey.isNotEmpty;
    final hasDesktopKey = c.companionElevenLabsConfigured;
    final statusLabel = hasUiKey
        ? 'Direct API key active'
        : (hasDesktopKey ? 'Companion key active' : 'Key needed (no Companion req.)');
    final statusColor = (hasUiKey || hasDesktopKey) ? colors.success : colors.warning;

    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.record_voice_over_outlined, size: 17, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text('ElevenLabs API (eleven_v3)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.text))),
              Pill(label: statusLabel, color: statusColor),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _apiKey,
            obscureText: _obscure,
            style: monoStyle(context, size: 12),
            decoration: InputDecoration(
              labelText: 'ELEVENLABS_API_KEY',
              hintText: 'Paste key (auto-saves) or import ~/.tokens',
              isDense: true,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _obscure ? 'Show key' : 'Hide key',
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                  IconButton(
                    tooltip: 'Save API key',
                    icon: Icon(Icons.check_rounded, size: 18, color: colors.primary),
                    onPressed: () => _saveKeyNow(toast: true),
                  ),
                ],
              ),
            ),
            onChanged: _scheduleSaveKey,
            onSubmitted: (_) => _saveKeyNow(toast: true),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _voiceId,
            style: monoStyle(context, size: 12),
            decoration: InputDecoration(
              labelText: 'Voice ID',
              hintText: 'rrIua2BxiuHg5SA4dAwK',
              isDense: true,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Reset to default voice',
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    onPressed: () {
                      const def = 'rrIua2BxiuHg5SA4dAwK';
                      _voiceSaveTimer?.cancel();
                      _voiceId.text = def;
                      c.settings.setElevenLabsVoiceId(def);
                    },
                  ),
                  IconButton(
                    tooltip: 'Apply Voice ID',
                    icon: Icon(Icons.check_rounded, size: 18, color: colors.primary),
                    onPressed: () {
                      _voiceSaveTimer?.cancel();
                      c.settings.setElevenLabsVoiceId(_voiceId.text);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Voice ID set to ${c.settings.elevenLabsVoiceId}'), behavior: SnackBarBehavior.floating),
                      );
                    },
                  ),
                ],
              ),
            ),
            onChanged: _scheduleSaveVoice,
            onSubmitted: (v) {
              _voiceSaveTimer?.cancel();
              c.settings.setElevenLabsVoiceId(v);
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _importing ? null : _importFromTokens,
                  icon: _importing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download_rounded, size: 16),
                  label: Text(_importing ? 'Importing…' : 'Import ~/.tokens'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _saveKeyNow(toast: true),
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Save key'),
              ),
            ],
          ),
          if (c.lastTtsImportStatus != null) ...[
            const SizedBox(height: 6),
            Text(
              c.lastTtsImportStatus!,
              style: monoStyle(context, size: 11, color: hasUiKey ? colors.success : colors.textMuted),
            ),
          ],
          if (c.services.lastTtsError != null) ...[
            const SizedBox(height: 6),
            Text('TTS error: ${c.services.lastTtsError}', style: monoStyle(context, size: 11, color: colors.danger)),
          ],
        ],
      ),
    );
  }
}

void _openAudioTagsSheet(BuildContext context, HarvController c) {
  showAppSheet<void>(
    context,
    builder: (_) => _AudioTagsSheet(controller: c),
  );
}

class _AudioTagsSheet extends StatefulWidget {
  final HarvController controller;
  const _AudioTagsSheet({required this.controller});
  @override
  State<_AudioTagsSheet> createState() => _AudioTagsSheetState();
}

class _AudioTagsSheetState extends State<_AudioTagsSheet> {
  final TextEditingController _sample = TextEditingController(
    text: '[calm] Hey there... [curious] want me to test another Eleven v3 delivery tag?',
  );

  static const _groups = <String, List<String>>{
    '1. Emotions & Mood': [
      '[excited]', '[happy]', '[playful]', '[amazed]', '[proud]', '[awe]',
      '[calm]', '[peaceful]', '[thoughtful]', '[reflective]', '[curious]', '[wistful]', '[resigned]',
      '[nervous]', '[anxious]', '[worried]', '[scared]', '[stressed]', '[frustrated]', '[upset]', '[mad]', '[sorrowful]', '[tired]',
      '[sarcastic]', '[sarcastic tone]', '[sarcastically]', '[deadpan]', '[matter-of-fact]', '[dramatic tone]',
    ],
    '2. Non-Verbal Sounds & Reactions': [
      '[laughs]', '[giggle]', '[soft chuckle]', '[sigh]', '[sighs]', '[gasps]', '[gasp]',
      '[breathes]', '[gulps]', '[stammers]', '[hesitates]', '[sniff]', '[sobbing]', '[cries]', '[groans]',
    ],
    '3. Volume & Vocal Delivery': [
      '[whispers]', '[whispering]', '[softly]', '[quietly]', '[understated]',
      '[loudly]', '[shouts]', '[shouting]', '[booming]',
    ],
    '4. Pacing, Rhythm & Emphasis': [
      '[pause]', '[pauses]', '[continues after a beat]', '[rushed]', '[rapid-fire]',
      '[slows down]', '[slowly]', '[deliberate]', '[drawn out]', '[emphasized]', '[stress on next word]',
    ],
    '5. Custom & Combined Cues': [
      '[whispering, fearful]', '[soft, breathless tone]', '[low, gravelly voice]',
    ],
  };

  @override
  void dispose() {
    _sample.dispose();
    super.dispose();
  }

  void _insertTag(String tag) {
    final cur = _sample.text;
    final sel = _sample.selection;
    final start = sel.isValid ? sel.start : cur.length;
    final end = sel.isValid ? sel.end : cur.length;
    final prefix = start > 0 && cur[start - 1] != ' ' ? ' ' : '';
    final inserted = '$prefix$tag ';
    final next = cur.replaceRange(start, end, inserted);
    _sample.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: start + inserted.length));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHeader(
          'ElevenLabs eleven_v3 Audio Tags',
          subtitle: 'Any natural-language [cue] stays active until the next tag. Tap a tag to insert & audition.',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _sample,
                  minLines: 1,
                  maxLines: 3,
                  style: monoStyle(context, size: 12),
                  decoration: const InputDecoration(hintText: '[calm] Type text with [tags]…', isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Speak sample',
                onPressed: () async {
                  final strictEleven = c.settings.ttsEngine == 'elevenlabs';
                  final ok = await c.speakText(_sample.text, allowFallback: !strictEleven);
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(c.services.lastTtsError ?? 'ElevenLabs TTS failed.'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.play_arrow_rounded),
              ),
              IconButton(
                tooltip: 'Stop',
                onPressed: () => c.services.stopSpeaking(),
                icon: const Icon(Icons.stop_rounded),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              for (final entry in _groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Text(entry.key, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.text)),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in entry.value)
                      ActionChip(
                        label: Text(tag, style: monoStyle(context, size: 11.5, color: colors.primary)),
                        onPressed: () {
                          _insertTag(tag);
                          copyWithToast(context, tag, label: 'Inserted & copied $tag');
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Tips: Use ... for hesitation, — for sharp breaks, ALL CAPS for vocal stress. Traditional SSML <break> tags are not used in eleven_v3.',
                style: TextStyle(fontSize: 11.5, color: colors.textMuted, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
