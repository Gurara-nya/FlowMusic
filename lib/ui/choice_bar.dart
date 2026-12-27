import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// A mutually exclusive choice on the same touch lens as the app's dock.
/// Values stay distinct from translated labels and changing result counts.
class ChoiceBar<T extends Object> extends StatelessWidget {
  const ChoiceBar({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String)> segments;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = segments.indexWhere((item) => item.$1 == value);
    assert(active >= 0);
    return SizedBox(
      height:
          44 +
          (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0.0, 6.0),
      width: double.infinity,
      child: RepaintBoundary(
        child: FloatingNavigationBar(
          compact: true,
          destinations: [
            for (final (id, label) in segments)
              NavigationDockDestination.text(label, identity: id),
          ],
          selectedIndex: active,
          onSelected: (index) {
            if (index != active) onChanged(segments[index].$1);
          },
        ),
      ),
    );
  }
}
