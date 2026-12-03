import 'dart:io';

import 'package:image/image.dart' as img;

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln(
      'Usage: dart run tool/chroma_key_chathab_sheet.dart <input> <output>',
    );
    exitCode = 64;
    return;
  }

  final source = img.decodeImage(File(args[0]).readAsBytesSync());
  if (source == null) {
    stderr.writeln('Could not decode ${args[0]}');
    exitCode = 65;
    return;
  }

  // Keep the 3:2 cell geometry exact while capping texture memory on phones.
  final resized = img.copyResize(
    source,
    width: 1536,
    height: 1024,
    interpolation: img.Interpolation.cubic,
  );
  final output = resized.convert(numChannels: 4);

  for (final pixel in output) {
    final r = pixel.r.toDouble();
    final g = pixel.g.toDouble();
    final b = pixel.b.toDouble();
    final dominance = g - (r > b ? r : b);
    var alpha = ((145 - dominance) / 90).clamp(0.0, 1.0);
    if (g < 70 || dominance < 45) alpha = 1;

    // Remove green spill from antialiased edge pixels before premultiplication.
    final neutralGreen = (r > b ? r : b) * 1.04;
    final cleanedGreen = dominance > 35 && g > neutralGreen ? neutralGreen : g;
    pixel
      ..g = cleanedGreen.round()
      ..a = (alpha * 255).round();
  }

  File(args[1])
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(img.encodePng(output, level: 7));
  stdout.writeln('${args[1]} (${output.width}x${output.height})');
}
