import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/messages.dart';
import '../core/models/music_models.dart';
import '../core/player/player_controller.dart';
import '../ui/ui.dart';

/// Touch holds, secondary clicks and the keyboard menu key share one list.
class TrackMenu extends ConsumerWidget {
  const TrackMenu({
    super.key,
    required this.track,
    this.queueIndex,
    required this.child,
  });
  final Track track;
  final int? queueIndex;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MenuRegion(
    menuBuilder: (context) {
      final state = ref.read(playerControllerProvider);
      final player = ref.read(playerControllerProvider.notifier);
      final liked = state.isLiked(track);
      void add(bool next) {
        final changed = player.enqueue(track, next: next);
        showFlowBanner(
          !changed
              ? '歌曲已在队列中'
              : next
              ? '下一首播放「${track.name}」'
              : '已加入播放队列',
        );
      }

      return [
        if (track != state.currentTrack && state.hasTrack)
          PopupMenuItem(
            label: '下一首播放',
            glyph: MusicGlyphs.skipNext,
            onPressed: () => add(true),
          ),
        if (!state.queue.contains(track))
          PopupMenuItem(
            label: '加入播放队列',
            glyph: MusicGlyphs.queue,
            onPressed: () => add(false),
          ),
        PopupMenuItem(
          label: liked ? '取消喜欢' : '喜欢这首歌',
          glyph: liked ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
          onPressed: () => player.toggleLike(track),
        ),
        PopupMenuItem(
          label: '复制歌名',
          glyph: AppGlyphs.copy,
          onPressed: () => copyToClipboard(
            '${track.name} · ${track.artistNames}',
            toast: '已复制歌名和歌手',
          ),
        ),
        if (queueIndex case final index? when index != state.currentIndex)
          PopupMenuItem(
            label: '从队列移除',
            danger: true,
            onPressed: () {
              if (player.removeQueued(index, track)) showFlowBanner('已从播放队列移除');
            },
          ),
      ];
    },
    child: child,
  );
}
