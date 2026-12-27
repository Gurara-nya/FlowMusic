import 'package:flutter/widgets.dart';

import '../ui/motion/motion.dart';

/// Uses the same route on touch tablets, narrow windows and phones.
Future<T?> pushFlowPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(CollectionRoute<T>(builder: (_) => page));
