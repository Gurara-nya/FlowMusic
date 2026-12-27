// Run after creating the two versioned packages. Reads no GitHub credentials.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

Future<Map<String, Object>> releaseManifest(
  Directory directory,
  String build,
  String notes,
) async {
  if (!RegExp(r'^\d+\.\d+\.\d+\+\d+$').hasMatch(build)) {
    throw const FormatException('Use a stable version such as 1.7.0+12');
  }
  final parts = build.split('+');
  final files = <Map<String, Object>>[];
  for (final suffix in ['Android.apk', 'Windows-x64.zip']) {
    final name = 'FlowMusic-${parts.first}-${parts.last}-$suffix';
    final file = File(p.join(directory.path, name));
    final size = await file.length();
    if (size <= 0 || size > 512 * 1024 * 1024) {
      throw FormatException('Invalid package size for $name');
    }
    final digest = await sha256.bind(file.openRead()).single;
    files.add({'name': name, 'size': size, 'digest': 'sha256:$digest'});
  }
  return {
    'tag_name': 'v${parts.first}',
    'draft': false,
    'prerelease': false,
    'body': notes.trim(),
    'assets': files,
  };
}

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln(
      'dart run tool/release_manifest.dart <output directory> <release notes>',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final spec = await File('pubspec.yaml').readAsString();
  final build = RegExp(
    r'^version:\s*(\S+)',
    multiLine: true,
  ).firstMatch(spec)?.group(1);
  if (build == null) throw const FormatException('Missing version');
  final release = await releaseManifest(
    dir,
    build,
    await File(args.last).readAsString(),
  );
  final json = const JsonEncoder.withIndent('  ').convert(release);
  final output = File(p.join(dir.path, 'FlowMusic-update.json'));
  await output.writeAsString('$json\n', flush: true);
  stdout.writeln('Wrote ${release['tag_name']} to ${output.path}');
}
