import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Microphone recording with a live amplitude stream for the waveform.
class RecorderService {
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Amplitude>? _ampSub;
  final StreamController<double> _levels = StreamController<double>.broadcast();
  String? _path;
  DateTime? _startedAt;
  bool _recording = false;

  bool get isRecording => _recording;
  Stream<double> get levels => _levels.stream;
  String? get path => _path;
  Duration get elapsed => _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  Future<bool> start() async {
    if (_recording) return true;
    try {
      if (!await _recorder.hasPermission()) return false;
      final dir = await getTemporaryDirectory();
      _path = '${dir.path}/harvis_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100), path: _path!);
      _recording = true;
      _startedAt = DateTime.now();
      _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 60)).listen((a) {
        final db = a.current;
        // Map -50..0 dB to 0..1
        final norm = ((db + 50) / 50).clamp(0.05, 1.0).toDouble();
        if (!_levels.isClosed) _levels.add(norm);
      });
      return true;
    } catch (_) {
      _recording = false;
      return false;
    }
  }

  Future<String?> stop() async {
    if (!_recording) return null;
    _recording = false;
    try {
      await _ampSub?.cancel();
      _ampSub = null;
      final p = await _recorder.stop();
      return p ?? _path;
    } catch (_) {
      return _path;
    }
  }

  Future<void> cancel() async {
    try {
      await _ampSub?.cancel();
      _ampSub = null;
      if (_recording) await _recorder.stop();
    } catch (_) {}
    _recording = false;
    final p = _path;
    if (p != null) {
      try {
        final f = File(p);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    _path = null;
  }

  Future<void> dispose() async {
    await _ampSub?.cancel();
    await _levels.close();
    try {
      await _recorder.dispose();
    } catch (_) {}
  }
}

/// Plays recorded voice notes and TTS previews.
class VoicePlayerService {
  final AudioPlayer _player = AudioPlayer();
  final StreamController<bool> _state = StreamController<bool>.broadcast();
  String? _playingPath;

  Stream<bool> get playingStream => _state.stream;
  String? get playingPath => _playingPath;

  Future<void> toggle(String path) async {
    if (_playingPath == path && _player.state == PlayerState.playing) {
      await stop();
      return;
    }
    try {
      await _player.stop();
      await _player.play(DeviceFileSource(path));
      _playingPath = path;
      _state.add(true);
      _player.onPlayerComplete.first.then((_) {
        if (_playingPath == path) {
          _playingPath = null;
          if (!_state.isClosed) _state.add(false);
        }
      });
    } catch (_) {
      _playingPath = null;
      if (!_state.isClosed) _state.add(false);
    }
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
    _playingPath = null;
    if (!_state.isClosed) _state.add(false);
  }

  Future<void> dispose() async {
    try {
      await _player.dispose();
    } catch (_) {}
    await _state.close();
  }
}
