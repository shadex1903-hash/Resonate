import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One shared player avoids creating an audio engine for every room seat.
final roomGiftSoundServiceProvider = Provider<RoomGiftSoundService>((ref) {
  final service = RoomGiftSoundService();
  ref.onDispose(service.dispose);
  return service;
});

/// Plays the short local sound used when a voice gift arrives.
class RoomGiftSoundService {
  final AudioPlayer _player = AudioPlayer();
  bool _disposed = false;

  Future<void> playGiftChime() async {
    try {
      final muted = await const FlutterSecureStorage().read(
        key: 'voiceGiftSoundsMuted',
      );
      if (muted == 'true' || _disposed) return;
      await _player.stop();
      if (_disposed) return;
      await _player.play(BytesSource(_buildGiftChime()));
    } catch (_) {
      // A sound failure must never interrupt the live room.
    }
  }

  Uint8List _buildGiftChime() {
    const sampleRate = 22050;
    const durationSeconds = 1.05;
    final sampleCount = (sampleRate * durationSeconds).round();
    final data = ByteData(44 + sampleCount * 2);
    void writeText(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        data.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeText(0, 'RIFF');
    data.setUint32(4, 36 + sampleCount * 2, Endian.little);
    writeText(8, 'WAVE');
    writeText(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    writeText(36, 'data');
    data.setUint32(40, sampleCount * 2, Endian.little);

    const notes = [784.0, 988.0, 1175.0, 1568.0];
    for (var i = 0; i < sampleCount; i++) {
      final t = i / sampleRate;
      final noteIndex = math.min((t / 0.26).floor(), notes.length - 1);
      final noteTime = t - noteIndex * 0.26;
      final fadeIn = (noteTime / 0.025).clamp(0.0, 1.0);
      final fadeOut = ((0.26 - noteTime) / 0.08).clamp(0.0, 1.0);
      final envelope = math.min(fadeIn, fadeOut) *
          (1 - t / durationSeconds * 0.18);
      final wave =
          math.sin(2 * math.pi * notes[noteIndex] * t) * 0.24 * envelope;
      data.setInt16(44 + i * 2, (wave * 32767).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }

  void dispose() {
    _disposed = true;
    _player.dispose();
  }
}
