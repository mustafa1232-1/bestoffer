import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'chathab_3d_scene_view.dart';

Widget? buildScene(Chathab3dSceneController controller, String asset) =>
    _ChathabFrame(controller: controller, asset: asset);

class _ChathabFrame extends StatefulWidget {
  const _ChathabFrame({required this.controller, required this.asset});
  final Chathab3dSceneController controller;
  final String asset;

  @override
  State<_ChathabFrame> createState() => _ChathabFrameState();
}

class _ChathabFrameState extends State<_ChathabFrame> {
  web.HTMLIFrameElement? _frame;
  late final JSFunction _listener = _onMessage.toJS;

  void _onMessage(web.MessageEvent event) {
    final frame = _frame;
    if (frame == null ||
        event.origin != web.window.location.origin ||
        event.source != frame.contentWindow) {
      return;
    }
    final data = event.data.dartify();
    if (data is! Map || data['chathab'] is! String) return;
    try {
      widget.controller.deliver(jsonDecode(data['chathab'] as String));
    } on FormatException {
      // Ignore malformed foreign messages.
    }
  }

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('message', _listener);
    widget.controller.sender = (message) => _frame?.contentWindow?.postMessage(
      {'chathabIn': message}.jsify(),
      web.window.location.origin.toJS,
    );
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _listener);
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
