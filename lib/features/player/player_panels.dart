part of 'now_playing_page.dart';

class _CommentsPane extends StatelessWidget {
  const _CommentsPane({required this.playback});

  final PlaybackState playback;

  @override
  Widget build(BuildContext context) =>
      SpringSwap(resizes: false, fadeThrough: true, child: _body(context));

  Widget _body(BuildContext context) {
    if (playback.isLoadingComments) {
      return const Center(
        key: ValueKey('comments-loading'),
        child: ActivityIndicator(size: 24, color: Color(0xCCFFFFFF)),
      );
    }
    if (playback.comments.isEmpty) {
      return const Center(
        child: Text(
          '暂无热门评论',
          style: TextStyle(color: Color(0xB2FFFFFF), fontSize: 15),
        ),
      );
    }

    return _PlayerList(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FlowGeometry.edge,
            16,
            FlowGeometry.edge,
            36,
          ),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 96.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              final c = playback.comments[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DecoratedBox(
                  decoration: const ShapeDecoration(
                    color: Color(0x1CFFFFFF),
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.all(
                        Radius.circular(FlowRadius.row),
                      ),
                      side: BorderSide(color: Color(0x1EFFFFFF)),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ClipOval(
                              child: c.avatarUrl != null
                                  ? MusicArtwork.network(
                                      c.avatarUrl!,
                                      width: 28,
                                      height: 28,
                                    )
                                  : Container(
                                      width: 28,
                                      height: 28,
                                      color: const Color(0x33FFFFFF),
                                    ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                c.userName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFFFFFFF),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const GlyphIcon(
                              MusicGlyphs.heart,
                              size: 13,
                              color: Color(0x99FFFFFF),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${c.likedCount}',
                              style: const TextStyle(
                                color: Color(0x99FFFFFF),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Text(
                          c.content,
                          style: const TextStyle(
                            color: Color(0xEBFFFFFF),
                            fontSize: 14,
                            height: 1.45,
                          ),
                        ),
                        if (c.timeText.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            c.timeText,
                            style: const TextStyle(
                              color: Color(0x75FFFFFF),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }, childCount: playback.comments.length),
          ),
        ),
      ],
    );
  }
}

class _QueuePane extends StatelessWidget {
  const _QueuePane({required this.playback, required this.controller});

  final PlaybackState playback;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return _PlayerList(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FlowGeometry.edge,
            12,
            FlowGeometry.edge,
            36,
          ),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 62.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = playback.queue[index];
              final isCurrent = index == playback.currentIndex;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: TrackMenu(
                  track: item,
                  queueIndex: index,
                  child: PressSurface(
                    fill: isCurrent
                        ? const Color(0x28FFFFFF)
                        : const Color(0x00000000),
                    shape: AppShape.all(FlowRadius.row),
                    inkColor: const Color(0x40FFFFFF),
                    onPressed: isCurrent
                        ? controller.togglePlayPause
                        : () => controller.jumpToIndex(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: FlowGeometry.rowInset,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          TrackArtwork(
                            track: item,
                            current: isCurrent,
                            radius: FlowRadius.thumbnail,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isCurrent
                                        ? Color.lerp(
                                            context.colorScheme.primary,
                                            const Color(0xffffffff),
                                            .48,
                                          )!
                                        : const Color(0xFFFFFFFF),
                                    fontWeight: isCurrent
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0x9EFFFFFF),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            item.formattedDuration,
                            style: const TextStyle(
                              color: Color(0x85FFFFFF),
                              fontSize: 12,
                              fontFeatures: [ui.FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }, childCount: playback.queue.length),
          ),
        ),
      ],
    );
  }
}

/// A native scroll gesture owns the list until it reaches the top. Reuse
/// its velocity for dismissal without breaking a queue fling or a row tap.
class _PlayerList extends StatefulWidget {
  const _PlayerList({required this.slivers});
  final List<Widget> slivers;
  @override
  State<_PlayerList> createState() => _PlayerListState();
}

class _PlayerListState extends State<_PlayerList> {
  final _scroll = PullDownController(onPull: ExpandingSurface.pullDown);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: _scroll,
    physics: const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    ),
    slivers: widget.slivers,
  );
}
