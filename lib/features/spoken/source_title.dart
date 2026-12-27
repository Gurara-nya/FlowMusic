import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/spoken/source.dart';
import '../../ui/ui.dart';

class SourceTitle extends ConsumerWidget {
  const SourceTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(flowSourceProvider);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.35);
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.min(212.0 * scale, box.maxWidth);
        final showTitle = box.maxWidth > width + 123 * scale;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SpringReveal(
              visible: showTitle,
              axis: Axis.horizontal,
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(right: 18),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Flexible(
              child: SizedBox(
                width: width,
                child: ChoiceBar<FlowSource>(
                  key: const ValueKey('source-choice'),
                  segments: const [
                    (FlowSource.music, '网易云'),
                    (FlowSource.spoken, '喜马拉雅'),
                  ],
                  value: active,
                  onChanged: ref.read(flowSourceProvider.notifier).select,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
