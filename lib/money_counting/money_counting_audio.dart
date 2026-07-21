import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'counting_feel.dart';

/// Money-counting one-shot SFX via preloaded [AudioPool]s.
///
/// Each banknote flick has its own pool so rapid swipes never replace
/// AVPlayerItems on a shared player (avoids Darwin continuation leaks).
class MoneyCountingAudioController {
  MoneyCountingAudioController();

  static const _assetDir = 'audio/money_counting';
  static const _bundlePrefix = 'assets/audio/money_counting';

  static const flickFiles = [
    'banknote_flick0.mp3',
    'banknote_flick1.mp3',
    'banknote_flick2.mp3',
  ];
  static const resetFile = 'banknote_reset.mp3';

  final List<AudioPool> _flickPools = [];
  AudioPool? _resetPool;
  int _nextFlickPool = 0;
  int _audioRequestSeq = 0;
  bool _ready = false;
  bool _disposed = false;

  void _log(String message) {
    if (!CountingFeel.audioDebugLogging || !kDebugMode) return;
    debugPrint('[MONEY_AUDIO] $message');
  }

  void _logError(String message, Object e, StackTrace st) {
    debugPrint('[MONEY_AUDIO] $message: $e\n$st');
  }

  Future<void> preload() async {
    if (_disposed || _ready) return;
    _log('preload starting');

    try {
      try {
        await AudioPlayer.global.setAudioContext(
          AudioContext(
            iOS: AudioContextIOS(
              category: AVAudioSessionCategory.playback,
              options: const {
                AVAudioSessionOptions.mixWithOthers,
              },
            ),
            android: const AudioContextAndroid(
              isSpeakerphoneOn: true,
              stayAwake: false,
              contentType: AndroidContentType.sonification,
              usageType: AndroidUsageType.game,
              audioFocus: AndroidAudioFocus.gainTransientMayDuck,
            ),
          ),
        );
        _log('audio context configured');
      } catch (e, st) {
        _logError('audio context setup failed', e, st);
      }

      // Verify Flutter assets via rootBundle (does not touch AudioCache paths).
      for (final file in [...flickFiles, resetFile]) {
        final bundlePath = '$_bundlePrefix/$file';
        try {
          final data = await rootBundle.load(bundlePath);
          _log('rootBundle VERIFY OK file=$file bytes=${data.lengthInBytes}');
        } catch (e, st) {
          _logError('rootBundle VERIFY FAIL file=$file', e, st);
        }
      }

      // One preloaded pool per flick asset — source set once at create time.
      for (var i = 0; i < flickFiles.length; i++) {
        final path = '$_assetDir/${flickFiles[i]}';
        try {
          final pool = await AudioPool.createFromAsset(
            path: path,
            minPlayers: 2,
            maxPlayers: 4,
            playerMode: PlayerMode.mediaPlayer,
          );
          _flickPools.add(pool);
          _log('flick pool ready index=$i path=$path min=2 max=4');
        } catch (e, st) {
          _logError('flick pool create failed index=$i path=$path', e, st);
        }
      }

      try {
        _resetPool = await AudioPool.createFromAsset(
          path: '$_assetDir/$resetFile',
          minPlayers: 1,
          maxPlayers: 1,
          playerMode: PlayerMode.mediaPlayer,
        );
        _log('reset pool ready');
      } catch (e, st) {
        _logError('reset pool create failed', e, st);
      }

      _ready = true;
      _log('preload complete flickPools=${_flickPools.length}');
    } catch (e, st) {
      _logError('preload failed', e, st);
      _ready = true;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final pool in _flickPools) {
      try {
        await pool.dispose();
      } catch (_) {}
    }
    _flickPools.clear();
    try {
      await _resetPool?.dispose();
    } catch (_) {}
    _resetPool = null;
    _log('disposed');
  }

  /// Fire-and-forget success flick. Never blocks counting.
  ///
  /// [commitSequence] should match the `[MONEY_INPUT] commit` log.
  void playSuccessfulCount({int? commitSequence}) {
    if (!CountingFeel.audioEnabled || _disposed) return;
    if (_flickPools.isEmpty) {
      _log(
        'flick skipped — no pools ready '
        'sequence=${commitSequence ?? "-"}',
      );
      return;
    }

    final seq = commitSequence ?? ++_audioRequestSeq;
    final poolIndex = _nextFlickPool % _flickPools.length;
    _nextFlickPool = (_nextFlickPool + 1) % _flickPools.length;
    final pool = _flickPools[poolIndex];
    final volume = CountingFeel.flickVolume;

    _log('flick requested sequence=$seq pool=$poolIndex');
    unawaited(_startFlick(pool, poolIndex, seq, volume));

    // Paper-tap layer intentionally disabled for this reliability pass.
  }

  Future<void> _startFlick(
    AudioPool pool,
    int poolIndex,
    int seq,
    double volume,
  ) async {
    try {
      // Preloaded source — start/resume only. No setSource / AssetSource here.
      await pool.start(volume: volume.clamp(0.0, 1.0));
      _log('flick started sequence=$seq pool=$poolIndex');
    } catch (e, st) {
      // Do not mark assets permanently bad; pool saturation is transient.
      _logError(
        'flick failed sequence=$seq pool=$poolIndex',
        e,
        st,
      );
    }
  }

  void playFailedReturn() {
    // Disabled for this pass — keep method for call-site compatibility.
    if (!CountingFeel.failedPaperTapEnabled) return;
  }

  void playReset() {
    if (!CountingFeel.audioEnabled || _disposed) return;
    final pool = _resetPool;
    if (pool == null) {
      _log('reset skipped — pool not ready');
      return;
    }
    final seq = ++_audioRequestSeq;
    _log('reset requested sequence=$seq');
    unawaited(_startReset(pool, seq));
  }

  Future<void> _startReset(AudioPool pool, int seq) async {
    try {
      await pool.start(volume: CountingFeel.resetVolume.clamp(0.0, 1.0));
      _log('reset started sequence=$seq');
    } catch (e, st) {
      _logError('reset failed sequence=$seq', e, st);
    }
  }
}
