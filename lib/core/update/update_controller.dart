import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../settings/app_settings.dart';
import 'release_feed.dart';
import 'update_install.dart';

enum UpdatePhase {
  idle,
  checking,
  current,
  available,
  downloading,
  verifying,
  ready,
  installing,
  failed,
}

class UpdateState {
  const UpdateState(
    this.phase, {
    this.release,
    this.bytes = 0,
    this.message = '',
    this.file,
  });
  final UpdatePhase phase;
  final FlowRelease? release;
  final int bytes;
  final String message;
  final File? file;
  bool get busy => switch (phase) {
    UpdatePhase.checking ||
    UpdatePhase.verifying ||
    UpdatePhase.installing ||
    UpdatePhase.downloading => true,
    _ => false,
  };
  double get progress {
    final size = release?.asset?.size ?? 0;
    return size == 0 ? 0 : (bytes / size).clamp(0, 1);
  }
}

final appUpdateProvider = NotifierProvider<AppUpdateController, UpdateState>(
  AppUpdateController.new,
);

class AppUpdateController extends Notifier<UpdateState> {
  static const _checked = 'flow_checked_version_at';
  static const _snoozed = 'flow_dismissed_release';
  http.Client? _active;
  int _revision = 0;

  @override
  UpdateState build() {
    ref.onDispose(() {
      _revision++;
      _active?.close();
    });
    return const UpdateState(UpdatePhase.idle);
  }

  bool _valid(int id) => ref.mounted && _revision == id;

  void _finish(http.Client client) {
    client.close();
    if (identical(client, _active)) _active = null;
  }

  Future<void> check({bool silent = false}) async {
    if (state.busy) return;
    final feed = ref.read(releaseFeedProvider);
    if (silent) {
      if (state.phase != UpdatePhase.idle ||
          !ref.read(automaticChecksProvider)) {
        return;
      }
      final last = ref.read(sharedPreferencesProvider).getInt(_checked) ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - last;
      if (age >= 0 && age < const Duration(hours: 12).inMilliseconds) return;
    }
    final previous = state;
    final id = ++_revision;
    final client = _active = feed.client();
    state = const UpdateState(UpdatePhase.checking);
    try {
      final release = await feed.latest(client);
      if (!_valid(id)) return;
      if (release != null && release.isNewerThan(feed.current)) {
        final keep =
            previous.file != null &&
            previous.release?.asset?.digest == release.asset?.digest &&
            await previous.file!.exists();
        if (!_valid(id)) return;
        state = keep
            ? UpdateState(
                UpdatePhase.ready,
                release: release,
                file: previous.file,
                bytes: release.asset!.size,
              )
            : UpdateState(UpdatePhase.available, release: release);
      } else if (release == null) {
        state = const UpdateState(UpdatePhase.current, message: '暂时没有公开的正式版本');
      } else {
        state = const UpdateState(UpdatePhase.current, message: '已是最新版本');
      }
      if (silent && ref.mounted) {
        ref
            .read(sharedPreferencesProvider)
            .setInt(_checked, DateTime.now().millisecondsSinceEpoch)
            .ignore();
      }
    } catch (_) {
      if (_valid(id)) {
        state = silent
            ? previous
            : UpdateState(
                UpdatePhase.failed,
                release: previous.release,
                file: previous.file,
                message: '检查失败，请检查网络或在 GitHub 查看。',
              );
      }
    } finally {
      _finish(client);
    }
  }

  bool get shouldNotify {
    final release = state.release;
    return release != null &&
        ref.read(sharedPreferencesProvider).getString(_snoozed) !=
            release.version;
  }

  Future<void> dismiss() async {
    final release = state.release;
    if (release == null || state.phase != UpdatePhase.available) return;
    final id = _revision;
    try {
      final stored = await ref
          .read(sharedPreferencesProvider)
          .setString(_snoozed, release.version);
      if (stored && _valid(id)) {
        state = const UpdateState(UpdatePhase.idle, message: '已忽略本次提醒，仍可手动检查。');
      }
    } on Exception {
      if (_valid(id)) {
        state = UpdateState(
          UpdatePhase.available,
          release: release,
          message: '未能保存提醒设置。',
        );
      }
    }
  }

  Future<void> download() async {
    final release = state.release;
    final asset = release?.asset;
    if (state.busy || asset == null) return;
    final id = ++_revision;
    final feed = ref.read(releaseFeedProvider);
    final client = _active = feed.client();
    state = UpdateState(UpdatePhase.downloading, release: release);
    try {
      final file = await feed.download(
        client,
        asset,
        cancelled: () => !_valid(id),
        progress: (count) {
          if (_valid(id)) {
            state = UpdateState(
              UpdatePhase.downloading,
              release: release,
              bytes: count,
            );
          }
        },
        onVerify: () {
          if (_valid(id)) {
            state = UpdateState(
              UpdatePhase.verifying,
              release: release,
              bytes: asset.size,
            );
          }
        },
      );
      if (_valid(id)) {
        state = UpdateState(
          UpdatePhase.ready,
          release: release,
          bytes: asset.size,
          file: file,
        );
      }
    } catch (error) {
      if (_valid(id)) {
        state = UpdateState(
          UpdatePhase.failed,
          release: release,
          message: error is UpdateDamaged
              ? '校验未通过，已丢弃下载文件。'
              : '下载未完成，请重试或打开发布页。',
        );
      }
    } finally {
      _finish(client);
    }
  }

  void cancel() {
    if (state.phase != UpdatePhase.downloading) return;
    _revision++;
    _active?.close();
    _active = null;
    state = UpdateState(UpdatePhase.available, release: state.release);
  }

  Future<void> install() async {
    final item = state.release;
    final asset = item?.asset;
    final file = state.file;
    if (state.busy || file == null || asset == null) return;
    final id = ++_revision;
    state = UpdateState(
      UpdatePhase.verifying,
      release: item,
      bytes: asset.size,
    );
    try {
      if (!await asset.verifies(file)) throw const UpdateDamaged();
      if (!_valid(id)) return;
      state = UpdateState(
        UpdatePhase.installing,
        release: item,
        bytes: asset.size,
      );
      final message = await ref.read(updateInstallProvider)(file, asset);
      if (_valid(id)) {
        state = UpdateState(
          UpdatePhase.ready,
          release: item,
          file: file,
          bytes: asset.size,
          message: message,
        );
      }
    } catch (error) {
      if (_valid(id)) {
        state = UpdateState(
          UpdatePhase.failed,
          release: item,
          message: error is UpdateDamaged
              ? '文件校验未通过，请重新下载。'
              : '无法打开安装程序，请在发布页下载对应版本。',
        );
      }
    }
  }
}

final automaticChecksProvider = NotifierProvider<AutomaticChecks, bool>(
  AutomaticChecks.new,
);

class AutomaticChecks extends Notifier<bool> {
  static const key = 'flow_auto_check_releases';
  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(key) ?? true;
  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(sharedPreferencesProvider).setBool(key, enabled);
  }
}
