import 'dart:async';

import 'models.dart';

enum TransportErrorKind {
  network,
  unauthorized,
  protocol,
  notFound,
  conflict,
  sessionBusy,
  rateLimited,
  invalidRequest,
  server,
  cancelled,
}

class TransportException implements Exception {
  final String message;
  final TransportErrorKind kind;
  final int? status;
  final String? tag;
  const TransportException(this.message, this.kind, {this.status, this.tag});

  factory TransportException.network(String message) =>
      TransportException(message, TransportErrorKind.network);
  factory TransportException.unauthorized([String message = 'Authorization revoked or invalid']) =>
      TransportException(message, TransportErrorKind.unauthorized, status: 401);
  factory TransportException.protocol(String message) =>
      TransportException(message, TransportErrorKind.protocol, tag: 'ProtocolMismatch');
  factory TransportException.server(String message, [int? status, String? tag]) =>
      TransportException(message, TransportErrorKind.server, status: status, tag: tag);
  factory TransportException.invalid(String message, [String? tag]) =>
      TransportException(message, TransportErrorKind.invalidRequest, status: 400, tag: tag);
  factory TransportException.conflict(String message, [String? tag]) =>
      TransportException(message, TransportErrorKind.conflict, status: 409, tag: tag);

  bool get isNetwork => kind == TransportErrorKind.network;
  bool get isUnauthorized => kind == TransportErrorKind.unauthorized;
  bool get isProtocol => kind == TransportErrorKind.protocol;

  @override
  String toString() => 'TransportException(${kind.name}${status == null ? '' : ' $status'})${tag == null ? '' : ' [$tag]'}: $message';
}

class SessionRevertInfo {
  final String messageID;
  final List<FileDiffInfo> files;
  final bool staged;
  const SessionRevertInfo({required this.messageID, this.files = const [], this.staged = true});
}

/// An open terminal connection to one PTY.
abstract class TerminalSocket {
  Stream<String> get output;
  void send(String data);
  Future<void> resize(int rows, int cols);
  Future<void> close();
}

/// Transport abstraction for the OpenCode server. Implemented by
/// [HttpOpenCodeTransport] (real server) and [SimulatorTransport] (offline
/// sandbox implementing the same contract).
abstract class OpenCodeTransport {
  String get baseUrl;
  String? get pinnedFingerprint;
  bool get isSimulator => false;

  Future<void> dispose();

  // Server & pairing
  Future<ServerInfo> info();
  Future<PairingCode> createPairingCode();
  Future<String> redeemPairCode(String code);
  Stream<SessionEvent> events();

  // Sessions
  Future<List<SessionInfo>> listSessions({String? search, bool? archived, String? directory, int? limit});
  Future<SessionInfo> createSession({String? directory, String? title, String? agent, ModelRef? model, String? parentID});
  Future<SessionInfo> getSession(String id);
  Future<void> updateSession(String id, {String? title, bool? archived});
  Future<void> deleteSession(String id);
  Future<SessionInfo> forkSession(String id, {String? before});
  Future<InboxItem> prompt(
    String sessionID, {
    required String text,
    List<PromptFile> files = const [],
    List<String> agents = const [],
    String? delivery,
    String? id,
    String? agent,
    ModelRef? model,
  });
  Future<void> command(String sessionID, {required String name, String text = '', String? delivery});
  Future<void> shell(String sessionID, String command);
  Future<bool> interrupt(String sessionID, {bool resume = false});
  Future<void> compact(String sessionID);
  Future<void> setAgent(String sessionID, String agent);
  Future<void> setModel(String sessionID, ModelRef model);
  Future<List<SessionMessage>> messages(String sessionID, {int? limit, String? type, String? order});
  Future<List<SessionMessage>> context(String sessionID);
  Future<SessionRevertInfo> revertStage(String sessionID, String messageID, {bool files = true});
  Future<void> revertCommit(String sessionID);
  Future<void> revertClear(String sessionID);
  Future<List<FileDiffInfo>> sessionDiff(String sessionID, {String? from, String? to});
  Future<ContextUsage> contextUsage(String sessionID);
  Future<List<InboxItem>> inbox(String sessionID);
  Future<void> cancelInbox(String sessionID, String inboxID);
  Future<SessionExport> exportSession(String sessionID);
  Future<SessionStats> stats();
  Future<Map<String, bool>> activeSessions();

  // Permissions & forms
  Future<List<PermissionRequest>> listPermissions({String? directory});
  Future<List<PermissionRequest>> listSessionPermissions(String sessionID);
  Future<void> replyPermission(String sessionID, String requestID, String decision, {String? message});
  Future<List<SavedPermission>> listSavedPermissions();
  Future<void> deleteSavedPermission(String id);
  Future<List<FormInfo>> listForms(String sessionID);
  Future<void> replyForm(String sessionID, String formID, Map<String, dynamic> answer);
  Future<void> cancelForm(String sessionID, String formID, {String? message});

  // Catalog
  Future<List<ProviderInfo>> listProviders({String? directory});
  Future<List<ModelInfo>> listModels({String? directory});
  Future<List<AgentInfo>> listAgents({String? directory});
  Future<List<McpServerInfo>> listMcp({String? directory});
  Future<void> connectMcp(String server, {String? directory});
  Future<void> disconnectMcp(String server, {String? directory});
  Future<List<SkillInfo>> listSkills({String? directory});
  Future<List<CommandInfo>> listCommands({String? directory});

  // Files, VCS, worktrees
  Future<List<FsEntry>> listFs(String path, {String? directory});
  Future<String> readFs(String path, {String? directory});
  Future<List<int>> readFsBytes(String path, {String? directory});
  Future<List<FsEntry>> findFs(String query, {String? directory, int limit = 30});
  Future<VcsInfo> vcs({String? directory});
  Future<List<VcsFileStatus>> vcsStatus({String? directory});
  Future<List<String>> vcsBranches({String? directory});
  Future<List<FileDiffInfo>> vcsDiff({String mode = 'working', String? directory, String? base});
  Future<List<WorktreeInfo>> listWorktrees(String projectID);
  Future<WorktreeInfo> createWorktree(String projectID, {String? branch, String? name, String? directory});
  Future<void> removeWorktree(String projectID, String directory, {bool force = false});

  // PTY & voice
  Future<List<PtyInfo>> listPty({String? directory});
  Future<PtyInfo> createPty({String? command, List<String> args = const [], String? cwd, String? title, String? directory});
  Future<PtyInfo> updatePty(String id, {int? rows, int? cols, String? title, String? directory});
  Future<void> deletePty(String id, {String? directory});
  Future<TerminalSocket> connectPty(String id, {int? rows, int? cols, String? directory});
  Future<List<VoiceModelInfo>> listVoiceModels();
  Future<void> setSessionInstruction(String sessionID, {required String key, required Object? value});
  Future<void> removeSessionInstruction(String sessionID, {required String key});
}
