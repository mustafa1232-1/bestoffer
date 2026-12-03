import 'package:flutter/material.dart';

import 'domino_scene_io.dart'
    if (dart.library.js_interop) 'domino_scene_web.dart'
    as platform;

/// The link between the table page and the app. The page only draws and
/// reports taps; every request is made by the app.
class DominoSceneController {
  void Function(Map<String, dynamic> message)? onMessage;
  void Function(Map<String, dynamic> message)? sender;

  /// Off while something of the app is drawn over the page: in a browser the
  /// page's frame would take the taps meant for it.
  final interactive = ValueNotifier<bool>(true);

  void send(Map<String, dynamic> message) => sender?.call(message);

  /// Called by the platform view with what the page posted.
  void deliver(Object? message) {
    if (message is Map && message['type'] is String) {
      onMessage?.call(Map<String, dynamic>.from(message));
    }
  }

  void dispose() {
    onMessage = null;
    sender = null;
    interactive.dispose();
  }
}

const dominoPageAsset = 'assets/games/domino/index.html';

/// Null when this device has no web view (desktop builds).
Widget? buildDominoScene(DominoSceneController controller) =>
    platform.buildScene(controller, dominoPageAsset);
