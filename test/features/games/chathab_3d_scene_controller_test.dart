import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/games/ui/chathab/chathab_3d_scene_view.dart';

void main() {
  test('3D scene bridge accepts only typed renderer messages', () {
    final controller = Chathab3dSceneController();
    final received = <Map<String, dynamic>>[];
    controller.onMessage = received.add;

    controller.deliver({'type': 'ready'});
    controller.deliver({'unexpected': true});
    controller.deliver('ready');

    expect(received, [
      const {'type': 'ready'},
    ]);
    controller.dispose();
  });

  test('3D scene bridge forwards the latest game state', () {
    final controller = Chathab3dSceneController();
    Map<String, dynamic>? sent;
    controller.sender = (message) => sent = message;

    controller.send({
      'type': 'state',
      'state': {
        'seats': [
          {'spot': 'center', 'speaking': true},
        ],
      },
    });

    expect(sent?['type'], 'state');
    expect((sent?['state'] as Map)['seats'], hasLength(1));
    controller.dispose();
  });
}
