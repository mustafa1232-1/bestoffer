import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_design_system/core_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The two looks a phone can give the apps (they follow the system setting).
final themeLooks = <String, ThemeData>{
  'light': AppTheme.light(),
  'dark': AppTheme.dark(),
};

/// Scaffolds are see-through and the apps paint the page colour behind them.
Widget themeBackdrop(BuildContext context, Widget? child) => ColoredBox(
  color: context.maslakiTokens.backgroundPrimary,
  child: child ?? const SizedBox.shrink(),
);

Future<void> loadAppFonts() async {
  final font = FontLoader('TajawalLocal')
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'));
  await font.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

void usePhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

Color? _textColor(InlineSpan span) {
  Color? color;
  span.visitChildren((child) {
    if (child is TextSpan && (child.text ?? '').trim().isNotEmpty) {
      color = child.style?.color ?? span.style?.color;
      return false;
    }
    return true;
  });
  return color;
}

/// Every visible text must stand out from what is drawn behind it. The
/// background is the most common pixel under the text. Disabled controls are
/// skipped. With UI_SNAPSHOT_DIR set, also writes the screen to a PNG there.
Future<void> expectLegible(
  WidgetTester tester,
  String name, {
  double minimum = 4,
}) async {
  final size = tester.view.physicalSize;
  final layer =
      // ignore: invalid_use_of_protected_member
      tester.binding.renderViews.first.layer! as OffsetLayer;
  late final ByteData pixels;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    pixels = (await image.toByteData())!;
    final dir = Platform.environment['UI_SNAPSHOT_DIR'];
    if (dir != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$dir/$name.png').writeAsBytes(png!.buffer.asUint8List());
    }
    image.dispose();
  });

  final width = size.width.toInt();
  final problems = <String>[];
  var checked = 0;
  for (final element in find.byType(RichText).hitTestable().evaluate()) {
    final widget = element.widget as RichText;
    final text = widget.text.toPlainText().trim();
    final color = _textColor(widget.text);
    if (text.isEmpty || color == null) continue;
    if (widget.text.style?.fontFamily == 'MaterialIcons') continue;
    final button = element.findAncestorWidgetOfExactType<InkWell>();
    if (button != null && button.onTap == null) continue;
    final box = element.renderObject! as RenderBox;
    final rect = (box.localToGlobal(Offset.zero) & box.size).intersect(
      Offset.zero & size,
    );
    if (rect.width < 2 || rect.height < 2) continue;
    final counts = <int, int>{};
    for (var y = rect.top.ceil(); y < rect.bottom.floor(); y += 1) {
      for (var x = rect.left.ceil(); x < rect.right.floor(); x += 1) {
        final rgba = pixels.getUint32((y * width + x) * 4);
        counts[rgba] = (counts[rgba] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) continue;
    final rgba = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final background = Color(0xFF000000 | (rgba.key >> 8));
    final ratio = _contrast(Color.alphaBlend(color, background), background);
    checked += 1;
    if (ratio < minimum) {
      problems.add(
        '"$text" ${ratio.toStringAsFixed(2)} '
        '${color.toARGB32().toRadixString(16)} on '
        '${background.toARGB32().toRadixString(16)}',
      );
    }
  }
  expect(checked, greaterThan(2), reason: 'no text was checked on $name');
  expect(problems, isEmpty, reason: 'hard to read on $name');
}
