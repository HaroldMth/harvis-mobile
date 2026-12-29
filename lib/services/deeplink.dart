import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Receives `harvis://pair?...` deep links from Android and exposes them as a
/// [ValueNotifier] so the app can pair in one tap from a Telegram button.
class DeepLinkService {
  static const MethodChannel _ch = MethodChannel('harvis/deeplink');
  static final ValueNotifier<Map<String, String>?> pending = ValueNotifier(null);

  static Future<void> init() async {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onLink' && call.arguments is String) {
        final parsed = parse(call.arguments as String);
        if (parsed != null) pending.value = parsed;
      }
      return null;
    });
    try {
      final initial = await _ch.invokeMethod<String>('initialLink');
      if (initial != null && initial.isNotEmpty) {
        final parsed = parse(initial);
        if (parsed != null) pending.value = parsed;
      }
    } catch (_) {
      // platform not available (desktop/tests)
    }
  }

  /// `harvis://pair?url=...&code=...&companion=...&ccode=...`
  static Map<String, String>? parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    final q = uri.queryParameters;
    final url = q['url'] ?? q['desktop'] ?? q['server'];
    final code = q['code'] ?? q['pair'] ?? q['pairing'];
    if (url == null || url.isEmpty || code == null || code.isEmpty) return null;
    final out = <String, String>{'url': url.trim(), 'code': code.trim()};
    final companion = q['companion'] ?? q['companionUrl'];
    final ccode = q['ccode'] ?? q['companionCode'];
    if (companion != null && companion.isNotEmpty) out['companion'] = companion.trim();
    if (ccode != null && ccode.isNotEmpty) out['ccode'] = ccode.trim();
    return out;
  }
}
