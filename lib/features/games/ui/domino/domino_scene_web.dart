import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'domino_scene_view.dart';

Widget? buildScene(DominoSceneController controller, String asset) =>
    _DominoFrame(controller: controller, asset: asset);

class _DominoFrame extends StatefulWidget {
  const _DominoFrame({required this.controller, required this.asset});

  final DominoSceneController controller;
  final String asset;

  @override
  State<_DominoFrame> createState() => _DominoFrameState();
}

class _DominoFrameState extends State<_DominoFrame> {
  web.HTMLIFrameElement? _frame;
  late final JSFunction _listener = _onMessage.toJS;

  void _onInteractive() => _frame?.style.pointerEvents =
      widget.controller.interactive.value ? 'auto' : 'none';

  void _onMessage(web.MessageEvent event) {
    final frame = _frame;
    if (frame == null ||
        event.origin != web.window.location.origin ||
        event.source != frame.contentWindow) {
      return;
    }
    final data = event.data.dartify();
    if (data is! Map || data['domino'] is! String) return;
    try {
      widget.controller.deliver(jsonDecode(data['domino'] as String));
    } on FormatException {
      // Not one of ours.
    }
  }

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('message', _listener);
    widget.controller.interactive.addListener(_onInteractive);
    widget.controller.sender = (message) => _frame?.contentWindow?.postMessage(
      {'dominoIn': message}.jsify(),
      web.window.location.origin.toJS,
    );
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _listener);
    widget.controller.interactive.removeListener(_onInteractive);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      _frame = frame;
      frame.style
        ..border = '0'
        ..width = '100%'
        ..height = '100%';
      frame.src = ui_web.assetManager.getAssetUrl(widget.asset);
    },
  );
}
