import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import 'player_controller.dart';

/// Synchronizes playback metadata, transport actions, and close-to-tray
/// preferences with the native Win32 system tray icon in `flutter_window.cpp`.
class WindowsSystemTrayBridge {
  WindowsSystemTrayBridge._(this._root) {
    _channel.setMethodCallHandler(_handleNativeCall);
    _playbackSub = _root.listen<PlaybackState>(
      playerPresentationProvider,
      (_, _) => _pushState(),
      fireImmediately: true,
    );
    _closePrefSub = _root.listen<bool>(
      appSettingsProvider.select((s) => s.closeToTray),
      (_, _) => _pushState(),
    );
  }

  static const _channel = MethodChannel('com.gurara.flowmusic/windows_tray');
  static WindowsSystemTrayBridge? _active;

  static void attach(ProviderContainer root) {
    if (!Platform.isWindows) return;
    _active?.dispose();
    _active = WindowsSystemTrayBridge._(root);
  }

  final ProviderContainer _root;
  late final ProviderSubscription<PlaybackState> _playbackSub;
  late final ProviderSubscription<bool> _closePrefSub;

  PlayerController get _controller =>
      _root.read(playerControllerProvider.notifier);

  void dispose() {
    _playbackSub.close();
    _closePrefSub.close();
    _channel.setMethodCallHandler(null);
  }

  void _pushState() {
    final playback = _root.read(playerControllerProvider);
    final closeToTray = _root.read(appSettingsProvider).closeToTray;
    final track = playback.currentTrack;
    final payload = <String, Object?>{
      'closeToTray': closeToTray,
      'hasTrack': track != null,
      'isPlaying': playback.playWhenReady || playback.isPlaying,
      'isSpoken': playback.isSpokenTrack,
      'isLiked': playback.isLiked(track),
      'title': track?.name ?? '',
      'subtitle': track == null
          ? ''
          : (playback.isSpokenTrack && track.album.name.isNotEmpty
                ? track.album.name
                : track.artistNames),
    };
    _channel.invokeMethod<void>('updateTray', payload).ignore();
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method != 'onTrayAction') return null;
    final action = call.arguments?.toString() ?? '';
    switch (action) {
      case 'toggle':
        await _controller.togglePlayPause();
      case 'prev':
        await _controller.previous();
      case 'next':
        await _controller.next();
      case 'rewind15':
        await _controller.seekRelative(const Duration(seconds: -15));
      case 'ff15':
        await _controller.seekRelative(const Duration(seconds: 15));
      case 'like':
        if (_root.read(playerControllerProvider).currentTrack case final t?) {
          await _controller.toggleLike(t);
        }
      case 'beforeExit':
        _controller.stop();
    }
    return null;
  }
}
