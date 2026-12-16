import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One paired desktop (or the built-in sandbox simulator).
class ConnectionProfile {
  final String id;
  final String name;
  final String baseUrl;
  final String token;
  final String? fingerprint;
  final String? companionUrl;
  final String? companionToken;
  final String workspace;
  final bool isSandbox;

  const ConnectionProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.token,
    this.fingerprint,
    this.companionUrl,
    this.companionToken,
    this.workspace = '/home/harold/HARVIS',
    this.isSandbox = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'token': token,
        if (fingerprint != null) 'fingerprint': fingerprint,
        if (companionUrl != null) 'companionUrl': companionUrl,
        if (companionToken != null) 'companionToken': companionToken,
        'workspace': workspace,
        'isSandbox': isSandbox,
      };

  factory ConnectionProfile.fromJson(Map<String, dynamic> j) => ConnectionProfile(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? 'Desktop'}',
        baseUrl: '${j['baseUrl'] ?? ''}',
        token: '${j['token'] ?? ''}',
        fingerprint: j['fingerprint'] as String?,
        companionUrl: j['companionUrl'] as String?,
        companionToken: j['companionToken'] as String?,
        workspace: '${j['workspace'] ?? '/home/harold/HARVIS'}',
        isSandbox: j['isSandbox'] == true,
      );

  ConnectionProfile copyWith({
    String? name,
    String? baseUrl,
    String? token,
    String? fingerprint,
    String? companionUrl,
    String? companionToken,
    String? workspace,
  }) =>
      ConnectionProfile(
        id: id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        token: token ?? this.token,
        fingerprint: fingerprint ?? this.fingerprint,
        companionUrl: companionUrl ?? this.companionUrl,
        companionToken: companionToken ?? this.companionToken,
        workspace: workspace ?? this.workspace,
        isSandbox: isSandbox,
      );

  /// Host shown in the desktop switcher; never exposes the token.
  String get hostLabel {
    if (isSandbox) return 'Sandbox simulator';
    final u = Uri.tryParse(baseUrl);
    if (u == null) return baseUrl;
    return '${u.host}${u.hasPort ? ':${u.port}' : ''}';
  }
}

abstract class ProfileStore {
  Future<List<ConnectionProfile>> load();
  Future<void> save(List<ConnectionProfile> profiles);
}

/// Stores profiles (including tokens) in the platform secure storage.
class SecureProfileStore implements ProfileStore {
  static const _key = 'harvis.profiles.v1';
  final FlutterSecureStorage _storage;
  SecureProfileStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<List<ConnectionProfile>> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List).map((e) => ConnectionProfile.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<ConnectionProfile> profiles) async {
    await _storage.write(key: _key, value: jsonEncode(profiles.map((p) => p.toJson()).toList()));
  }
}

class MemoryProfileStore implements ProfileStore {
  List<ConnectionProfile> _profiles;
  MemoryProfileStore([List<ConnectionProfile>? initial]) : _profiles = initial ?? [];
  @override
  Future<List<ConnectionProfile>> load() async => List.of(_profiles);
  @override
  Future<void> save(List<ConnectionProfile> profiles) async {
    _profiles = List.of(profiles);
  }
}
