import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/update/release_feed.dart';
import '../../core/update/update_controller.dart';
import '../../ui/ui.dart';

Future<void> showUpdateSheet(BuildContext context) => showSheet<void>(
  context: context,
  builder: (_) => Scaffold(
    title: '软件更新',
    body: Builder(
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          context.contentTopPadding + 16,
          22,
          32,
        ),
        child: const UpdateCard(),
      ),
    ),
  ),
);

/// A single download belongs to the app, even if its sheet is closed.
class UpdateCard extends ConsumerWidget {
  const UpdateCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(appUpdateProvider);
    final current = ref.watch(releaseFeedProvider).current;
    final action = ref.read(appUpdateProvider.notifier);
    final release = status.release;
    final phase = status.phase;
    final theme = context.colorScheme;
    final muted = AppTextStyle.footnote
        .of(context)
        .copyWith(color: theme.onSurfaceVariant);
    final ready = phase == UpdatePhase.ready;
    final busy = phase == UpdatePhase.downloading;
    final update = release != null && release.isNewerThan(current);
    final heading = switch (phase) {
      UpdatePhase.checking => '正在检查更新',
      UpdatePhase.downloading => '正在下载 ${release?.version}',
      UpdatePhase.verifying => '正在校验安装包',
      UpdatePhase.ready => '版本 ${release?.version} 已就绪',
      UpdatePhase.installing => '正在准备安装',
      UpdatePhase.current => status.message,
      UpdatePhase.failed => '更新未完成',
      _ => update ? '发现新版本 ${release.version}' : '当前版本 $current',
    };
    Future<void> openPage() async {
      try {
        if (await launchUrl(
          release?.page ?? releasesPage,
          mode: LaunchMode.externalApplication,
        )) {
          return;
        }
      } catch (_) {}
      if (context.mounted) {
        BannerHost.maybeOf(context)
            ?.show('未能打开发布页，请检查默认浏览器', level: BannerLevel.warning);
      }
    }

    final label = ready
        ? (Platform.isWindows ? '更新并重启' : '安装更新')
        : busy
        ? '取消下载'
        : phase == UpdatePhase.failed
        ? (release?.asset == null ? '重试' : '重新下载')
        : update
        ? (release.asset == null ? '查看新版' : '下载更新')
        : '检查更新';
    final showButton = !status.busy || busy;
    final button = TonalButton(
      key: const ValueKey('update-action'),
      size: TonalButtonSize.compact,
      label: label,
      onPressed: !showButton
          ? null
          : busy
          ? action.cancel
          : ready
          ? action.install
          : update
          ? (release.asset != null ? action.download : openPage)
          : () => action.check(),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChangingText(
          heading,
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
        const SizedBox(height: 3),
        Text(update ? '已安装 $current' : 'GitHub · 正式版', style: muted),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final title = Row(
              children: [
                SizedBox.square(
                  dimension: 36,
                  child: Center(
                    child: status.busy && !busy
                        ? const ActivityIndicator()
                        : GlyphIcon(
                            update
                                ? AppGlyphs.arrowDown
                                : AppGlyphs.updateChannel,
                            size: 23,
                            color: theme.primary,
                          ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: info),
              ],
            );
            final tight =
                box.maxWidth < MediaQuery.textScalerOf(context).scale(292);
            return tight
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [title, button],
                  )
                : Row(
                    spacing: 8,
                    children: [
                      Expanded(child: title),
                      button,
                    ],
                  );
          },
        ),
        if (busy || phase == UpdatePhase.verifying || ready) ...[
          Semantics(
            value: '${(100 * status.progress).round()}%',
            label: '下载进度',
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: theme.onSurface.withValues(alpha: .1),
                shape: AppShape.full,
              ),
              child: SpringBuilder(
                value: status.progress,
                spring: Springs.fade,
                builder: (context, value, _) => FractionallySizedBox(
                  widthFactor: value.clamp(0, 1),
                  alignment: Alignment.centerLeft,
                  child: Container(
                    height: 6,
                    decoration: ShapeDecoration(
                      shape: AppShape.full,
                      color: theme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(
            '${(100 * status.progress).round()}%   ${_mb(status.bytes)} / ${_mb(release!.asset!.size)} MB',
            style: muted,
          ),
        ],
        if (status.message.isNotEmpty && status.message != heading)
          Text(status.message, style: muted),
        if (update && release.notes.isNotEmpty)
          Text(
            release.notes,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
        if (ready && Platform.isWindows)
          Text('更新会关闭播放器并重新打开，请先保存正在进行的操作。', style: muted),
        if (update || phase == UpdatePhase.failed)
          Wrap(
            runSpacing: 8,
            spacing: 8,
            children: [
              TonalButton(
                size: TonalButtonSize.compact,
                label: '在 GitHub 查看',
                onPressed: openPage,
              ),
              if (phase == UpdatePhase.available && action.shouldNotify)
                TonalButton(
                  size: TonalButtonSize.compact,
                  label: '忽略此版本',
                  onPressed: action.dismiss,
                ),
            ],
          ),
      ],
    );
  }

  static String _mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);
}
