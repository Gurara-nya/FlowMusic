import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'release_feed.dart';

typedef InstallUpdate = Future<String> Function(File, ReleaseAsset);
final updateInstallProvider = Provider<InstallUpdate>((ref) => installPackage);

Future<String> installPackage(File file, ReleaseAsset asset) async {
  if (Platform.isAndroid) {
    const bridge = MethodChannel('com.gurara.flowmusic/updates');
    final requested = await bridge.invokeMethod<bool>(
      'openInstaller',
      file.path,
    );
    return requested == true ? '请在系统界面确认安装。' : '请允许此来源安装应用，返回后再次点击安装。';
  }
  if (Platform.isWindows) {
    final installer = await rootBundle.loadString('assets/windows_update.ps1');
    final root = Platform.environment['SystemRoot'];
    if (root == null ||
        p.basename(Platform.resolvedExecutable).toLowerCase() !=
            'flowmusic.exe') {
      throw const FileSystemException('Not a portable FlowMusic installation');
    }
    final work = await file.parent.createTemp('apply-');
    final status = File(p.join(work.path, 'state'));
    final process = await Process.start(
      p.join(root, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe'),
      [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        installer,
      ],
      environment: {
        'FLOW_TARGET': Platform.resolvedExecutable,
        'FLOW_ARCHIVE': file.path,
        'FLOW_DIGEST': asset.digest,
        'FLOW_STAGE': work.path,
        'FLOW_PID': '$pid',
      },
      mode: ProcessStartMode.detached,
    );
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(seconds: 45)) {
      if (await status.exists()) {
        final result = (await status.readAsString()).trim();
        if (result == 'ready') {
          await ServicesBinding.instance.exitApplication(AppExitType.required);
          return '正在重新启动';
        }
        if (result == 'failed') {
          throw const FileSystemException('Cannot prepare update');
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw ProcessException('FlowMusic updater ($process.pid)', [], 'Timeout');
  }
  throw UnsupportedError('Open the releases page on this platform');
}
