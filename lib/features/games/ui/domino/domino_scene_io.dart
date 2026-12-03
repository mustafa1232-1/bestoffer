import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'domino_scene_view.dart';

Widget? buildScene(DominoSceneController controller, String asset) =>
    WebViewPlatform.instance == null
    ? null
    : _DominoWebView(controller: controller, asset: asset);

class _DominoWebView extends StatefulWidget {
  const _DominoWebView({required this.controller, required this.asset});

  final DominoSceneController controller;
  final String asset;

  @override
  State<_DominoWebView> createState() => _DominoWebViewState();
}

class _DominoWebViewState extends State<_DominoWebView> {
  late final WebViewController _web;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0C0806))
      ..addJavaScriptChannel(
        'DominoNative',
        onMessageReceived: (message) {
          try {
            widget.controller.deliver(jsonDecode(message.message));
          } on FormatException {
            // Not one of ours.
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (error) {
            if (error.errorType ==
                WebResourceErrorType.webContentProcessTerminated) {
              // iOS took the page's memory: it asks for the state again.
              unawaited(_web.loadFlutterAsset(widget.asset));
            } else if (error.isForMainFrame ?? false) {
              widget.controller.deliver(const {'type': 'unsupported'});
            }
          },
          // The page never leaves the bundled file.
          onNavigationRequest: (request) => request.url.startsWith('file://')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
        ),
      );
    widget.controller.sender = (message) {
      // JSON is valid JavaScript once the two line separators are escaped.
      final json = jsonEncode(message)
          .replaceAll(String.fromCharCode(0x2028), r'\u2028')
          .replaceAll(String.fromCharCode(0x2029), r'\u2029');
      unawaited(
        _web
            .runJavaScript('window.DominoScene&&DominoScene.receive($json)')
            .catchError((Object _) {}),
      );
    };
    unawaited(_web.loadFlutterAsset(widget.asset));
  }

  @override
  void dispose() {
    // The page may outlive this widget: its sound must not.
    unawaited(
      _web
          .runJavaScript("window.dispatchEvent(new Event('pagehide'))")
          .catchError((Object _) {}),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _web);
}
