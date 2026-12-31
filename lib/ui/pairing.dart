import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/theme.dart';
import '../services/deeplink.dart';
import '../state/controller.dart';
import 'widgets.dart';

class SplashScreen extends StatefulWidget {
  final String? message;
  final double progress;
  final String? targetUrl;
  final bool hasOfflineCache;
  final VoidCallback? onUseOfflineCache;
  final VoidCallback? onSwitchDesktop;
  const SplashScreen({
    super.key,
    this.message,
    this.progress = 0.15,
    this.targetUrl,
    this.hasOfflineCache = false,
    this.onUseOfflineCache,
    this.onSwitchDesktop,
  });
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);
  Timer? _elapsedTimer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AsciiHarvisHero(),
                  const SizedBox(height: 12),
                  FadeTransition(
                    opacity: Tween<double>(begin: 0.45, end: 1).animate(_pulse),
                    child: Text('HARVIS MOBILE · OPENCODE REMOTE', style: monoStyle(context, size: 11, color: c.textMuted, weight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 24),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.05, end: widget.progress.clamp(0.05, 1.0)),
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => LinearProgressIndicator(
                        value: value,
                        minHeight: 4,
                        backgroundColor: c.surfaceRaised,
                        color: c.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(widget.message ?? 'Starting HARVIS…', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.text)),
                  if (widget.targetUrl != null && widget.targetUrl!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${widget.targetUrl}${_seconds >= 2 ? ' · ${_seconds}s' : ''}',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 11, color: c.textMuted),
                    ),
                  ],
                  if (_seconds >= 2 && (widget.onUseOfflineCache != null || widget.onSwitchDesktop != null)) ...[
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        if (widget.hasOfflineCache && widget.onUseOfflineCache != null)
                          OutlinedButton.icon(
                            onPressed: widget.onUseOfflineCache,
                            icon: const Icon(Icons.offline_pin_outlined, size: 16),
                            label: const Text('Use offline cache'),
                          ),
                        if (widget.onSwitchDesktop != null)
                          TextButton.icon(
                            onPressed: widget.onSwitchDesktop,
                            icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                            label: const Text('Switch desktop'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PairingScreen extends StatefulWidget {
  const PairingScreen({super.key});
  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final _url = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController(text: 'Desktop');
  final _token = TextEditingController();
  final _companionUrl = TextEditingController();
  final _companionCode = TextEditingController();
  bool _showAdvanced = false;
  bool _showToken = false;
  bool _busy = false;
  PairingResult? _error;

  @override
  void initState() {
    super.initState();
    DeepLinkService.pending.addListener(_applyDeepLink);
    _applyDeepLink();
  }

  void _applyDeepLink() {
    final link = DeepLinkService.pending.value;
    if (link == null || !mounted || _busy) return;
    DeepLinkService.pending.value = null;
    setState(() {
      _url.text = link['url'] ?? _url.text;
      _code.text = link['code'] ?? _code.text;
      if (link['companion'] != null) {
        _companionUrl.text = link['companion']!;
        _showAdvanced = true;
      }
      if (link['ccode'] != null) _companionCode.text = link['ccode']!;
      _error = null;
    });
    // one-tap pairing: connect straight away with the link's credentials
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _submit();
    });
  }

  Future<void> _pasteLink() async {
    if (_busy) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = (data?.text ?? '').trim();
    if (!mounted) return;
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Clipboard is empty. Copy the pairing link first.'), behavior: SnackBarBehavior.floating));
      return;
    }
    final parsed = DeepLinkService.parse(raw) ?? _parsePairingPayload(raw);
    if (parsed == null || (parsed['url'] ?? '').isEmpty || (parsed['code'] ?? '').isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Clipboard does not contain a HARVIS pairing link.'), behavior: SnackBarBehavior.floating));
      return;
    }
    setState(() {
      _url.text = parsed['url']!;
      _code.text = parsed['code']!;
      if (parsed['companion'] != null) {
        _companionUrl.text = parsed['companion']!;
        _showAdvanced = true;
      }
      if (parsed['ccode'] != null) _companionCode.text = parsed['ccode']!;
      _error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _submit();
    });
  }

  @override
  void dispose() {
    DeepLinkService.pending.removeListener(_applyDeepLink);
    _url.dispose();
    _code.dispose();
    _name.dispose();
    _token.dispose();
    _companionUrl.dispose();
    _companionCode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = AppScope.read(context);
    final r = await c.pair(
      url: _url.text,
      code: _showToken ? null : _code.text,
      token: _showToken ? _token.text.trim() : null,
      name: _name.text.trim().isEmpty ? 'Desktop' : _name.text.trim(),
      companionUrl: _companionUrl.text.trim().isEmpty ? null : _companionUrl.text.trim(),
      companionCode: _companionCode.text.trim().isEmpty ? null : _companionCode.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r.ok ? null : r;
    });
    if (r.ok) return;
    if (r.errorTag == 'TlsFingerprintMismatch') {
      await _showFingerprintDialog(r);
    }
  }

  Future<void> _showFingerprintDialog(PairingResult r) async {
    final c = context.colors;
    final trust = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border)),
        title: Row(
          children: [
            Icon(Icons.gpp_maybe_rounded, color: c.warning),
            const SizedBox(width: 8),
            const Expanded(child: Text('Certificate changed')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('The desktop TLS certificate does not match the pinned fingerprint. Only continue if you expected this change.', style: TextStyle(fontSize: 13, color: c.textMuted, height: 1.4)),
              const SizedBox(height: 12),
              Text('PINNED', style: monoStyle(context, size: 10.5, color: c.textFaint, weight: FontWeight.w700)),
              const SizedBox(height: 3),
              SelectableText(r.expectedFingerprint ?? 'unknown', style: monoStyle(context, size: 11.5, color: c.text)),
              const SizedBox(height: 10),
              Text('PRESENTED', style: monoStyle(context, size: 10.5, color: c.textFaint, weight: FontWeight.w700)),
              const SizedBox(height: 3),
              SelectableText(r.actualFingerprint ?? 'unknown', style: monoStyle(context, size: 11.5, color: c.warning)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: c.warning, foregroundColor: Colors.black), onPressed: () => Navigator.pop(ctx, true), child: const Text('Trust new certificate')),
        ],
      ),
    );
    if (trust != true || !mounted) return;
    await _confirmTrust();
  }

  Future<void> _confirmTrust() async {
    setState(() => _busy = true);
    final c = AppScope.read(context);
    final r = await c.confirmFingerprint();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r.ok ? null : r;
    });
  }

  Future<void> _scanQr() async {
    final scanned = await showModalBottomSheet<Map<String, String>>(
      context: context,
      backgroundColor: context.colors.background,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => const _QrScannerSheet(),
    );
    if (scanned == null || !mounted) return;
    setState(() {
      if (scanned['url'] != null) _url.text = scanned['url']!;
      if (scanned['code'] != null) _code.text = scanned['code']!;
      if (scanned['companion'] != null) {
        _companionUrl.text = scanned['companion']!;
        _showAdvanced = true;
      }
      if (scanned['ccode'] != null) _companionCode.text = scanned['ccode']!;
      _error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('QR code read. Review and connect.'), behavior: SnackBarBehavior.floating));
  }

  Future<void> _sandbox() async {
    setState(() => _busy = true);
    await AppScope.read(context).pairSandbox();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final err = _error ?? c.lastPairingError;
    final soft = MediaQuery.sizeOf(context).width > 720;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: soft ? 760 : 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AsciiHarvisHero(compact: true),
                  const SizedBox(height: 10),
                  Text('Pair this device', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: colors.text)),
                  const SizedBox(height: 4),
                  Text('Connect to OpenCode on your desktop. Ask HARVIS for a one-time code on the desktop, or scan the pairing QR.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: colors.textMuted, height: 1.4)),
                  const SizedBox(height: 12),
                  const PairingPromptNotice(),
                  const SizedBox(height: 14),
                  if (err != null && !_busy) _ErrorBanner(result: err),
                  Panel(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text('Connect', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: colors.text))),
                            TextButton.icon(
                              onPressed: _busy ? null : _pasteLink,
                              icon: const Icon(Icons.content_paste_rounded, size: 18),
                              label: const Text('Paste link'),
                            ),
                            TextButton.icon(
                              onPressed: _busy ? null : _scanQr,
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                              label: const Text('Scan QR'),
                            ),
                          ],
                        ),
                        TextField(
                          controller: _url,
                          enabled: !_busy,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          decoration: const InputDecoration(labelText: 'Desktop URL', hintText: 'http://192.168.1.20:18791', prefixIcon: Icon(Icons.dns_outlined)),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 10),
                        if (!_showToken)
                          TextField(
                            controller: _code,
                            enabled: !_busy,
                            autocorrect: false,
                            style: monoStyle(context, size: 18, weight: FontWeight.w700, height: 1.2),
                            textAlign: TextAlign.center,
                            decoration: const InputDecoration(labelText: 'Pairing code', counterText: '', hintText: '6 digits or OpenCode code'),
                            onSubmitted: (_) => _submit(),
                          )
                        else
                          TextField(
                            controller: _token,
                            enabled: !_busy,
                            obscureText: true,
                            decoration: const InputDecoration(labelText: 'Access token (from service.json)', prefixIcon: Icon(Icons.key_rounded)),
                            onSubmitted: (_) => _submit(),
                          ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _name,
                          enabled: !_busy,
                          decoration: const InputDecoration(labelText: 'Desktop name', prefixIcon: Icon(Icons.computer_rounded)),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
                            child: Text(_showAdvanced ? 'Hide options' : 'More options', style: TextStyle(color: colors.primary, fontSize: 13)),
                          ),
                        ),
                        if (_showAdvanced) ...[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text('Use access token directly', style: TextStyle(fontSize: 13.5, color: colors.text)),
                            value: _showToken,
                            onChanged: (v) => setState(() => _showToken = v),
                          ),
                          TextField(
                            controller: _companionUrl,
                            enabled: !_busy,
                            keyboardType: TextInputType.url,
                            decoration: const InputDecoration(labelText: 'HARVIS companion URL (optional)', hintText: 'http://192.168.1.20:18792', prefixIcon: Icon(Icons.settings_remote_outlined)),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _companionCode,
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Companion pairing code (optional)', prefixIcon: Icon(Icons.pin_outlined)),
                          ),
                          const SizedBox(height: 8),
                          Text('HTTPS connections pin the desktop certificate fingerprint (SHA-256). Clear-text HTTP is for trusted LANs.', style: TextStyle(fontSize: 12, color: colors.textFaint, height: 1.35)),
                        ],
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _submit,
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                          icon: _busy ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary)) : const Icon(Icons.lock_open_rounded),
                          label: Text(_busy ? 'Connecting…' : 'Connect'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _sandbox,
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                          icon: const Icon(Icons.science_outlined, size: 18),
                          label: const Text('Try the offline Sandbox'),
                        ),
                      ],
                    ),
                  ),
                  if (c.profiles.isNotEmpty) ...[
                    const SectionTitle('Saved desktops'),
                    for (final p in c.profiles)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Panel(
                          onTap: _busy
                              ? null
                              : () async {
                                  setState(() => _busy = true);
                                  await c.switchProfile(p.id);
                                  if (mounted) setState(() => _busy = false);
                                },
                          child: Row(
                            children: [
                              Icon(p.isSandbox ? Icons.science_outlined : (p.fingerprint != null ? Icons.verified_user_outlined : Icons.computer_rounded), color: p.isSandbox ? colors.secondary : colors.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(p.name, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: colors.text)),
                                    Text(p.isSandbox ? 'Sandbox simulator' : p.baseUrl, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: colors.textMuted)),
                                  ],
                                ),
                              ),
                              if (!p.isSandbox && p.fingerprint != null) Pill(label: 'pinned', color: colors.success),
                              IconButton(
                                tooltip: 'Remove desktop',
                                icon: Icon(Icons.delete_outline_rounded, size: 20, color: colors.textMuted),
                                onPressed: _busy ? null : () => c.removeProfile(p.id),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 8),
                  Text('Sandbox runs a full in-memory OpenCode simulator on this phone. It is always labelled Sandbox and never connects to a real desktop.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: colors.textFaint, height: 1.35)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final PairingResult result;
  const _ErrorBanner({required this.result});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (icon, title) = switch (result.errorTag) {
      'PairingExpired' => (Icons.timer_off_outlined, 'Pairing code expired'),
      'RateLimited' => (Icons.speed_rounded, 'Too many attempts'),
      'PairingInvalid' => (Icons.pin_outlined, 'Invalid pairing code'),
      'TlsFingerprintMismatch' => (Icons.gpp_maybe_rounded, 'Certificate mismatch'),
      'TlsError' => (Icons.enhanced_encryption_outlined, 'TLS error'),
      'ProtocolMismatch' => (Icons.swap_horiz_rounded, 'Protocol mismatch'),
      'RevokedAuth' => (Icons.no_encryption_gmailerrorred_rounded, 'Access revoked'),
      'InvalidUrl' => (Icons.link_off_rounded, 'Invalid URL'),
      'Unreachable' => (Icons.wifi_off_rounded, 'Desktop unreachable'),
      _ => (Icons.error_outline_rounded, 'Pairing failed'),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.dangerSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.danger.withValues(alpha: 0.45))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 14)),
                const SizedBox(height: 2),
                Text(result.errorMessage ?? 'Something went wrong', style: TextStyle(color: c.textMuted, fontSize: 12.5, height: 1.35)),
                if (result.errorTag == 'PairingExpired') Text('Codes expire after a short time. Ask HARVIS for a new code and try again.', style: TextStyle(color: c.textMuted, fontSize: 12, height: 1.35)),
                if (result.errorTag == 'RateLimited') Text('Wait a minute before trying again.', style: TextStyle(color: c.textMuted, fontSize: 12, height: 1.35)),
                if (result.errorTag == 'PairingInvalid') Text('Check the 6 digits shown on the desktop.', style: TextStyle(color: c.textMuted, fontSize: 12, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QrScannerSheet extends StatefulWidget {
  const _QrScannerSheet();
  @override
  State<_QrScannerSheet> createState() => _QrScannerSheetState();
}

class _QrScannerSheetState extends State<_QrScannerSheet> {
  final MobileScannerController _ctrl = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates, formats: const [BarcodeFormat.qrCode]);
  bool _handled = false;
  String? _hint;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final parsed = _parsePairingPayload(raw.trim());
      if (parsed == null) {
        setState(() => _hint = 'This QR code is not a HARVIS pairing code.');
        continue;
      }
      _handled = true;
      Navigator.of(context).pop(parsed);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Column(
        children: [
          const SheetHeader('Scan pairing QR', subtitle: 'Point the camera at the QR on the HARVIS desktop'),
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(
                    controller: _ctrl,
                    onDetect: _onDetect,
                    errorBuilder: (ctx, error) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.no_photography_outlined, color: c.textMuted, size: 36),
                            const SizedBox(height: 8),
                            Text('Camera unavailable: ${error.errorCode.name}', style: TextStyle(color: c.textMuted, fontSize: 13)),
                            const SizedBox(height: 6),
                            Text('Enter the URL and 6-digit code by hand instead.', style: TextStyle(color: c.textFaint, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 220,
                        height: 220,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: c.primary, width: 2.5)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_hint != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(_hint!, style: TextStyle(color: c.warning, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}

/// Accepts `harvis://pair?...`, `opencode://pair?...`, or an http(s) link
/// with `code=`/`url=` query parameters, or a plain `url|code` payload.
Map<String, String>? _parsePairingPayload(String raw) {
  Map<String, String> build(Map<String, String> q) {
    final url = q['url'] ?? q['desktop'] ?? q['server'];
    final code = q['code'] ?? q['pair'] ?? q['pairing'];
    if (url == null || url.trim().isEmpty || code == null || code.trim().isEmpty) return const {};
    final out = <String, String>{'url': url.trim(), 'code': code.trim()};
    final companion = q['companion'] ?? q['companionUrl'];
    final ccode = q['ccode'] ?? q['companionCode'];
    if (companion != null && companion.trim().isNotEmpty) out['companion'] = companion.trim();
    if (ccode != null && ccode.trim().isNotEmpty) out['ccode'] = ccode.trim();
    return out;
  }
  final uri = Uri.tryParse(raw);
  if (uri != null) {
    final direct = build(uri.queryParameters);
    if (direct.isNotEmpty) return direct;
    final frag = uri.fragment;
    if (frag.isNotEmpty && frag.contains('=')) {
      final fu = Uri.tryParse('x://x?$frag');
      if (fu != null) {
        final fromFrag = build(fu.queryParameters);
        if (fromFrag.isNotEmpty) return fromFrag;
      }
    }
  }
  if (raw.contains('|')) {
    final parts = raw.split('|');
    if (parts.length >= 2 && parts[0].trim().isNotEmpty) return {'url': parts[0].trim(), 'code': parts[1].trim()};
  }
  if (raw.contains(RegExp(r'^https?://'))) {
    // A bare URL is still useful: prefill it and let the user type the code.
    return {'url': raw};
  }
  return null;
}

/// Full-screen error states: protocol mismatch, revoked auth, TLS mismatch,
/// and generic failures. Always offers a way forward.
class ErrorStateScreen extends StatelessWidget {
  const ErrorStateScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = context.colors;
    final phase = c.phase;
    final (icon, color, title, body, actions) = switch (phase) {
      ConnectionPhase.protocolMismatch => (
          Icons.swap_horiz_rounded,
          colors.warning,
          'Protocol mismatch',
          'The desktop speaks a different OpenCode protocol version than this app. ${c.lastError ?? ''}\n\nUpdate OpenCode on the desktop, or update HARVIS Mobile, then retry.',
          <Widget>[
            FilledButton(onPressed: c.retryConnection, child: const Text('Retry')),
            OutlinedButton(onPressed: c.signOutToPairing, child: const Text('Pair another desktop')),
          ],
        ),
      ConnectionPhase.revoked => (
          Icons.no_encryption_gmailerrorred_rounded,
          colors.danger,
          'Access revoked',
          'This phone is no longer authorized. The token was revoked or the desktop password changed. Pair again with a fresh code to restore access.',
          <Widget>[
            FilledButton(onPressed: c.signOutToPairing, child: const Text('Pair again')),
            OutlinedButton(onPressed: c.retryConnection, child: const Text('Retry connection')),
          ],
        ),
      ConnectionPhase.tlsMismatch => (
          Icons.gpp_maybe_rounded,
          colors.warning,
          'Certificate mismatch',
          'The desktop TLS certificate changed since this device was paired. ${c.lastPairingError?.errorMessage ?? ''}\n\nCheck the fingerprints in Diagnostics before you trust the new certificate.',
          <Widget>[
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: colors.warning, foregroundColor: Colors.black),
              onPressed: () async {
                final r = await c.confirmFingerprint();
                if (!r.ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.errorMessage ?? 'Could not trust certificate')));
                }
              },
              child: const Text('Trust new certificate'),
            ),
            OutlinedButton(onPressed: c.signOutToPairing, child: const Text('Back to pairing')),
          ],
        ),
      _ => (
          Icons.error_outline_rounded,
          colors.danger,
          'Connection failed',
          c.phaseMessage ?? 'The connection could not be established. Check that the desktop is on and OpenCode is running on port 18791.',
          <Widget>[
            FilledButton(onPressed: c.retryConnection, child: const Text('Retry')),
            OutlinedButton(onPressed: c.signOutToPairing, child: const Text('Pair another desktop')),
          ],
        ),
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(icon, size: 54, color: color),
                  const SizedBox(height: 14),
                  Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: colors.text)),
                  const SizedBox(height: 8),
                  Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: colors.textMuted, height: 1.45)),
                  const SizedBox(height: 18),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('DIAGNOSTICS', style: monospaceLabel(context)),
                        const SizedBox(height: 6),
                        _kv(context, 'Desktop', c.profile?.baseUrl ?? 'not paired'),
                        _kv(context, 'Phase', phase.name),
                        if (c.profile?.fingerprint != null) _kv(context, 'Pinned fingerprint', c.profile!.fingerprint!),
                        if (c.lastPairingError?.actualFingerprint != null) _kv(context, 'Presented fingerprint', c.lastPairingError!.actualFingerprint!),
                        if (c.lastError != null) _kv(context, 'Last error', c.lastError!),
                        _kv(context, 'App protocol', 'opencode-mobile/1 (SSE + HTTP)'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 8), child: SizedBox(height: 46, child: a)),
                  if (c.profiles.length > 1) ...[
                    const SizedBox(height: 8),
                    const SectionTitle('Other saved desktops'),
                    for (final p in c.profiles)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.computer_rounded, color: colors.textMuted),
                        title: Text(p.name, style: TextStyle(fontSize: 14, color: colors.text)),
                        subtitle: Text(p.isSandbox ? 'Sandbox simulator' : p.baseUrl, style: monoStyle(context, size: 11, color: colors.textMuted)),
                        trailing: TextButton(onPressed: () => c.switchProfile(p.id), child: const Text('Use')),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 120, child: Text(k, style: TextStyle(fontSize: 12, color: c.textMuted))),
          Expanded(child: SelectableText(v, style: monoStyle(context, size: 11.5, color: c.text))),
        ],
      ),
    );
  }
}

TextStyle monospaceLabel(BuildContext context) => TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: context.colors.textFaint);
