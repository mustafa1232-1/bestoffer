import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'chathab_3d_scene_view.dart';

Widget? buildScene(Chathab3dSceneController controller, String asset) =>
    WebViewPlatform.instance == null
    ? null
    : _ChathabWebView(controller: controller, asset: asset);

class _ChathabWebView extends StatefulWidget {
  const _ChathabWebView({required this.controller, required this.asset});
  final Chathab3dSceneController controller;
  final String asset;

  @override
  State<_ChathabWebView> createState() => _ChathabWebViewState();
}

class _ChathabWebViewState extends State<_ChathabWebView> {
  late final WebViewController _web;

  /// Images the page may ask for: bundled files next to it, or the branding
  /// folder (`../../../branding/…`). Nothing else is ever read for it.
  static final _assetName = RegExp(r'^(\.\./)*[a-z_]+\.(webp|png)$');

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF120B07))
      ..addJavaScriptChannel(
        'ChathabNative',
        onMessageReceived: (message) {
          try {
            final data = jsonDecode(message.message);
            if (data is Map && data['type'] == 'asset') {
              unawaited(_sendAsset(data['name']));
              return;
            }
            widget.controller.deliver(data);
          } on FormatException {
            // Ignore messages not produced by our bundled scene.
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (error) {
            if (error.errorType ==
                WebResourceErrorType.webContentProcessTerminated) {
              unawaited(_web.loadFlutterAsset(widget.asset));
            } else if (error.isForMainFrame ?? false) {
              widget.controller.deliver(const {'type': 'unsupported'});
            }
          },
          onNavigationRequest: (request) => request.url.startsWith('file://')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
        ),
      );
    widget.controller.sender = _send;
    unawaited(_web.loadFlutterAsset(widget.asset));
  }

  void _send(Map<String, dynamic> message) {
    final json = jsonEncode(message)
        .replaceAll(String.fromCharCode(0x2028), r' ')
        .replaceAll(String.fromCharCode(0x2029), r' ');
    unawaited(
      _web
          .runJavaScript('window.ChathabScene&&ChathabScene.receive($json)')
          .catchError((Object _) {}),
    );
  }

  /// The page runs from a file:// URL. Its opaque origin makes WebGL refuse
  /// sibling file:// images as cross-origin, so the page asks for each bundled
  /// image and gets it back as a data URL, which WebGL accepts.
  Future<void> _sendAsset(Object? name) async {
    if (name is! String || !_assetName.hasMatch(name)) return;
    final path = Uri.parse(widget.asset).resolve(name).path;
    if (!path.startsWith('assets/games/chathab/scene3d/') &&
        !path.startsWith('assets/branding/')) {
      return;
    }
    try {
      final bytes = await rootBundle.load(path);
      if (!mounted) return;
      final mime = path.endsWith('.png') ? 'image/png' : 'image/webp';
      final data = base64Encode(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      _send({'type': 'asset', 'name': name, 'data': 'data:$mime;base64,$data'});
    } catch (_) {
      // A missing image keeps the page's transparent placeholder.
    }
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _web);
}
