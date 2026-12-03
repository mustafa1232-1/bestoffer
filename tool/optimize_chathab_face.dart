import 'dart:io';

import 'package:image/image.dart' as img;

/// Keeps generated character textures small enough for low-end phones while
/// retaining alpha. Usage: dart run tool/optimize_chathab_face.dart in out.
void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln(
      'usage: optimize_chathab_face.dart <input.png> <output.png>',
    );
    exitCode = 64;
    return;
  }
  final decoded = img.decodePng(File(args[0]).readAsBytesSync());
  if (decoded == null) {
    stderr.writeln('invalid PNG: ${args[0]}');
    exitCode = 65;
    return;
  }
  final resized = img.copyResize(
    decoded,
    width: 512,
    height: 512,
    interpolation: img.Interpolation.cubic,
  );
  File(args[1]).writeAsBytesSync(img.encodePng(resized, level: 9));
}
