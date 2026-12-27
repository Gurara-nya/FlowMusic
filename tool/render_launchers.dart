// Run with flutter test tool/render_launchers.dart from the project root.
// The four bars are also used by the single-color notification icon.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

const _res = 'android/app/src/main/res';
const _mac = 'macos/Runner/Assets.xcassets/FlowMusic.appiconset';

enum _Layer { tile, background, foreground, mono }

Future<Uint8List> _render(int size, [_Layer layer = _Layer.tile]) async {
  const area = Rect.fromLTWH(0, 0, 100, 100);
  final recorder = PictureRecorder();
  final c = Canvas(recorder)..scale(size / 100);
  final icon = RSuperellipse.fromRectAndRadius(
    area.deflate(2),
    const Radius.circular(24),
  );
  if (layer == _Layer.tile) c.clipRSuperellipse(icon, doAntiAlias: true);
  if (layer == _Layer.tile || layer == _Layer.background) {
    c.drawRect(
      area,
      Paint()
        ..shader = Gradient.linear(
          const Offset(9, 0),
          const Offset(90, 100),
          const [Color(0xff26304e), Color(0xff1e1d31), Color(0xff33233f)],
          const [0, .5, 1],
        ),
    );
    for (final (x, y, r, color) in const [
      (18.0, 16.0, 67.0, Color(0x976986ce)),
      (94.0, 65.0, 59.0, Color(0x874e4ba3)),
      (40.0, 105.0, 59.0, Color(0x9cac506c)),
    ]) {
      c.drawRect(
        area,
        Paint()
          ..shader = Gradient.radial(Offset(x, y), r, [
            color,
            color.withValues(alpha: 0),
          ]),
      );
    }
    if (layer == _Layer.tile) {
      c.drawRSuperellipse(
        icon,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7
          ..shader = Gradient.linear(
            const Offset(35, 0),
            const Offset(70, 95),
            const [Color(0x96ffffff), Color(0x0fffffff), Color(0x47d5c3fb)],
            const [0, .5, 1],
          ),
      );
    }
  }
  if (layer != _Layer.background) {
    c.translate(50, 50);
    // Keep the adaptive foreground in the launcher's safe circle.
    if (layer != _Layer.tile) c.scale(.70);
    c.rotate(-.095);
    final wave = Path();
    for (final (x, top, h) in const [
      (-25.5, -8.0, 27.0),
      (-8.5, -27.0, 57.0),
      (8.5, -16.0, 34.0),
      (25.5, -26.0, 42.0),
    ]) {
      wave.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 6, top, 12, h),
          const Radius.circular(6),
        ),
      );
    }
    if (layer == _Layer.mono) {
      c.drawPath(wave, Paint()..color = const Color(0xffffffff));
    } else {
      if (size > 32) {
        c.drawPath(
          wave.shift(const Offset(0, 4)),
          Paint()
            ..color = const Color(0x77130b34)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
      c.drawPath(
        wave,
        Paint()
          ..shader = Gradient.linear(
            const Offset(-20, -20),
            const Offset(11, 30),
            const [
              Color(0xfff9fbff),
              Color(0xffdaeaff),
              Color(0xffd2befe),
              Color(0xffffd9dd),
            ],
            const [0, .33, .72, 1],
          ),
      );
      if (size > 32) {
        c.drawPath(
          wave,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .92
            ..shader = Gradient.linear(
              const Offset(-5, -19),
              const Offset(10, 21),
              const [Color(0xcaffffff), Color(0x63ffffff), Color(0xcfffffff)],
              const [0, .5, 1],
            ),
        );
      }
    }
  }
  final picture = recorder.endRecording();
  final frame = await picture.toImage(size, size);
  try {
    final png = await frame.toByteData(format: ImageByteFormat.png);
    return png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    frame.dispose();
    picture.dispose();
  }
}

Future<void> _save(String name, Uint8List data) async {
  final file = File(name);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(data);
}

Future<void> _windows(Map<int, Uint8List> images) async {
  final frames = images.entries.where((entry) => entry.key <= 256).toList();
  final table = ByteData(6 + 16 * frames.length);
  void put16(int i, int value) => table.setUint16(i, value, Endian.little);
  void put32(int i, int value) => table.setUint32(i, value, Endian.little);
  put16(2, 1);
  put16(4, frames.length);
  var offset = table.lengthInBytes;
  for (final (index, frame) in frames.indexed) {
    final start = 6 + 16 * index;
    final side = frame.key % 256;
    table.setUint8(start, side);
    table.setUint8(start + 1, side);
    put16(start + 4, 1);
    put16(start + 6, 32);
    put32(start + 8, frame.value.length);
    put32(start + 12, offset);
    offset += frame.value.length;
  }
  final ico = BytesBuilder(copy: false)..add(table.buffer.asUint8List());
  for (final frame in frames) {
    ico.add(frame.value);
  }
  await _save('windows/runner/resources/flow_music.ico', ico.takeBytes());
}

void main() {
  test('export original launcher artwork for each target', () async {
    final images = <int, Uint8List>{
      for (final side in [16, 24, 32, 48, 64, 128, 256, 512, 1024])
        side: await _render(side),
    };
    await _windows(images);
    for (final entry in images.entries) {
      if ([24, 48].contains(entry.key)) continue;
      await _save('$_mac/flow_${entry.key}.png', entry.value);
    }
    await _save('$_res/mipmap-xxxhdpi/flow_music.png', await _render(192));
    for (final layer in [_Layer.background, _Layer.foreground, _Layer.mono]) {
      await _save(
        '$_res/drawable-nodpi/flow_${layer.name}.png',
        await _render(432, layer),
      );
    }
    expect(images.length, 9);
  });
}
