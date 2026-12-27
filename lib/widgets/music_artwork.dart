import 'package:flutter/widgets.dart';

import '../design_system/cover_source.dart';

/// A cover keeps painting its last decoded frame while the next request runs.
/// The new frame fades *over* an opaque base. Neither layer ever fades to black.
class MusicArtwork extends StatefulWidget {
  const MusicArtwork({
    super.key,
    required this.image,
    this.width,
    this.height,
    this.placeholder,
  });

  MusicArtwork.network(
    String? url, {
    super.key,
    this.width,
    this.height,
    this.placeholder,
  }) : image = url == null || url.isEmpty ? null : CoverImage(url);

  final ImageProvider? image;
  final double? width;
  final double? height;
  final Widget? placeholder;

  @override
  State<MusicArtwork> createState() => _MusicArtworkState();
}

class _MusicArtworkState extends State<MusicArtwork>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 285),
  )..addStatusListener(_settle);
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _base, _incoming, _queued;
  bool _pending = false;
  int _generation = 0;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_generation == 0) _resolve();
  }

  @override
  void didUpdateWidget(MusicArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  void _detach() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  void _resolve() {
    final generation = ++_generation;
    _detach();
    _queued?.dispose();
    _queued = null;
    _pending = false;
    final provider = widget.image;
    if (provider == null) {
      _offer(null);
      return;
    }
    final stream = provider.resolve(createLocalImageConfiguration(context));
    _stream = stream;
    void receive(ImageInfo? info, bool sync) {
      if (!mounted || generation != _generation || _stream != stream) {
        info?.dispose();
        return;
      }
      _detach();
      if (sync && _base == null && !_fade.isAnimating) {
        _base = info;
      } else {
        setState(() => _offer(info));
      }
    }

    final listener = ImageStreamListener(
      receive,
      onError: (_, _) => receive(null, false),
    );
    _listener = listener;
    stream.addListener(listener);
  }

  void _offer(ImageInfo? frame) {
    if (_fade.isAnimating) {
      _queued?.dispose();
      _queued = frame;
      _pending = true;
    } else if (_still || (_base == null && frame == null)) {
      _base?.dispose();
      _base = frame;
    } else {
      _incoming = frame;
      _fade.forward(from: 0);
    }
  }

  void _settle(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    setState(() {
      _base?.dispose();
      _base = _incoming;
      _incoming = null;
      if (_pending) {
        _pending = false;
        final next = _queued;
        _queued = null;
        _offer(next);
      }
    });
  }

  @override
  void dispose() {
    _detach();
    _fade.dispose();
    _base?.dispose();
    _incoming?.dispose();
    _queued?.dispose();
    super.dispose();
  }

  Widget _layer(ImageInfo? frame) => frame == null
      ? widget.placeholder ?? const ColoredBox(color: Color(0xFF282B31))
      : RawImage(image: frame.image, scale: frame.scale, fit: BoxFit.cover);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        _layer(_base),
        if (_fade.isAnimating)
          FadeTransition(opacity: _fade, child: _layer(_incoming)),
      ],
    ),
  );
}
