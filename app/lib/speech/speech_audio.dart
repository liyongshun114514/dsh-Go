// Dart side of `dsh/speech` (android/.../speech/SpeechPlugin.kt): PCM streams
// played as they arrive. One stream plays at a time; opening one stops the
// one before.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

sealed class SpeechAudioEvent {
  const SpeechAudioEvent();
}

enum PlayPhase { start, done, stopped, error }

/// A stream started, played to its end, was stopped, or failed.
final class PlayEvent extends SpeechAudioEvent {
  const PlayEvent(this.id, this.phase);
  final String id;
  final PlayPhase phase;
}

/// How loud the stream [id] is right now (0–1), timed to what is heard.
final class PlayLevel extends SpeechAudioEvent {
  const PlayLevel(this.id, this.value);
  final String id;
  final double value;
}

class SpeechAudio {
  SpeechAudio([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('dsh/speech') {
    _channel.setMethodCallHandler(_heard);
  }

  final MethodChannel _channel;
  final _events = StreamController<SpeechAudioEvent>.broadcast();

  Stream<SpeechAudioEvent> get events => _events.stream;

  Future<void> _heard(MethodCall call) async {
    if (call.method != 'event') return;
    final args = call.arguments;
    if (args is! Map) return;
    double value() => ((args['value'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final event = switch (args['type']) {
      'play' => switch (PlayPhase.values.asNameMap()[args['what']]) {
        final phase? when args['id'] is String => PlayEvent(args['id'] as String, phase),
        _ => null,
      },
      'playLevel' when args['id'] is String => PlayLevel(args['id'] as String, value()),
      _ => null,
    };
    if (event != null && !_events.isClosed) _events.add(event);
  }

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Opens stream [id] of PCM16 mono at [rate]. False when it can't play.
  Future<bool> open(String id, {int rate = 24000}) async =>
      await _invoke<bool>('open', {'id': id, 'rate': rate}) ?? false;

  /// Queues [bytes] on stream [id]; the bytes now waiting to play, or -1 when
  /// the stream is gone.
  Future<int> write(String id, Uint8List bytes) async => await _invoke<int>('write', {'id': id, 'bytes': bytes}) ?? -1;

  /// The bytes waiting to play on stream [id], or -1 when it is gone.
  Future<int> waiting(String id) async => await _invoke<int>('waiting', {'id': id}) ?? -1;

  /// Nothing more for [id]: it reports done once the last sample is heard.
  Future<void> end(String id) => _invoke<void>('end', {'id': id});

  Future<void> stop() => _invoke<void>('stop');

  /// OH's owned coordinator must observe a failed native retirement or EOF
  /// handoff. These use the existing channel protocol without swallowing errors.
  Future<void> stopChecked() => _channel.invokeMethod<void>('stop');
  Future<void> endChecked(String id) => _channel.invokeMethod<void>('end', {'id': id});

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_events.close());
  }
}

final speechAudioProvider = Provider<SpeechAudio>((ref) {
  final audio = SpeechAudio();
  ref.onDispose(audio.dispose);
  return audio;
});
