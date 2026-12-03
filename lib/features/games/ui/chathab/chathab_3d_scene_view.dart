import 'package:flutter/material.dart';

import 'chathab_3d_scene_io.dart'
    if (dart.library.js_interop) 'chathab_3d_scene_web.dart'
    as platform;

/// A deliberately small bridge: game rules stay in Flutter/the server while
/// the bundled page only renders the low-poly cafe and its character motion.
class Chathab3dSceneController {
  void Function(Map<String, dynamic> message)? onMessage;
  void Function(Map<String, dynamic> message)? sender;

  void send(Map<String, dynamic> message) => sender?.call(message);

  void deliver(Object? message) {
    if (message is Map && message['type'] is String) {
      onMessage?.call(Map<String, dynamic>.from(message));
    }
  }

  void dispose() {
    onMessage = null;
    sender = null;
  }
}

const chathab3dPageAsset = 'assets/games/chathab/scene3d/index.html';

/// Null on platforms without an embedded web view. The caller then uses the
/// accessible 2.5D fallback instead of leaving a blank or broken table.
Widget? buildChathab3dScene(Chathab3dSceneController controller) =>
    platform.buildScene(controller, chathab3dPageAsset);
