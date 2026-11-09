import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/diagnostics/build_identity_guard.dart';

void main() {
  late Map<String, dynamic> matrix;

  setUpAll(() {
    final file = File('tool/release/android_apps.json');
    matrix = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  });

  test('release matrix maps each app to its own target and package', () {
    final apps = matrix['apps'] as Map<String, dynamic>;

    expect(apps['user']['flavor'], 'user');
    expect(apps['user']['target'], 'lib/main.dart');
    expect(apps['user']['applicationId'], 'com.maslaki.user');

    expect(apps['store']['flavor'], 'store');
    expect(apps['store']['target'], 'lib/main_store.dart');
    expect(apps['store']['applicationId'], 'com.maslaki.store');

    expect(apps['delivery']['flavor'], 'delivery');
    expect(apps['delivery']['target'], 'lib/main_delivery.dart');
    expect(apps['delivery']['applicationId'], 'com.maslaki.delivery');

    expect(apps['captain']['flavor'], 'captain');
    expect(apps['captain']['target'], 'lib/main_captain.dart');
    expect(apps['captain']['applicationId'], 'com.maslaki.captain');
  });

  test('non-user release apps are never built from lib/main.dart', () {
    final apps = matrix['apps'] as Map<String, dynamic>;

    for (final key in const ['store', 'delivery', 'captain']) {
      expect(apps[key]['target'], isNot('lib/main.dart'), reason: key);
    }
  });

  test('runtime identity guard uses the same package contract', () {
    final apps = matrix['apps'] as Map<String, dynamic>;

    expect(BuildIdentitySpec.user.applicationId, apps['user']['applicationId']);
    expect(
      BuildIdentitySpec.store.applicationId,
      apps['store']['applicationId'],
    );
    expect(
      BuildIdentitySpec.delivery.applicationId,
      apps['delivery']['applicationId'],
    );
    expect(
      BuildIdentitySpec.captain.applicationId,
      apps['captain']['applicationId'],
    );
  });

  test('Android 16 edge-to-edge contract stays enabled for every flavor', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final activity = File(
      'android/app/src/main/kotlin/com/maslaki/user/MainActivity.kt',
    ).readAsStringSync();
    final systemUi = File('lib/core/platform/edge_to_edge_system_ui.dart')
        .readAsStringSync();
    final styles = <String>[
      File('android/app/src/main/res/values/styles.xml').readAsStringSync(),
      File('android/app/src/main/res/values-night/styles.xml')
          .readAsStringSync(),
    ].join('\n');

    expect(gradle, contains('targetSdk = maxOf(flutter.targetSdkVersion, 36)'));
    expect(activity, contains('WindowCompat.enableEdgeToEdge(window)'));
    expect(activity, isNot(contains('androidx.activity.enableEdgeToEdge')));
    expect(systemUi, contains('SystemUiMode.edgeToEdge'));
    expect(styles, isNot(contains('windowOptOutEdgeToEdgeEnforcement')));
  });

  test('store Android surface removes the native calling service and permissions', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final storeManifest = File(
      'android/app/src/store/AndroidManifest.xml',
    ).readAsStringSync();

    expect(
      gradle,
      contains('if (name == "store") "android.app.Application"'),
    );
    expect(storeManifest, contains('android.permission.RECORD_AUDIO'));
    expect(storeManifest, contains('android.permission.MANAGE_OWN_CALLS'));
    expect(storeManifest, contains('CallkitNotificationService'));
    expect(
      RegExp('tools:node="remove"').allMatches(storeManifest).length,
      greaterThanOrEqualTo(7),
    );
  });

  test('delivery and captain keep dedicated call entry points', () {
    expect(
      File('lib/main_delivery.dart').readAsStringSync(),
      contains('runDeliveryAppBootstrap'),
    );
    expect(
      File('lib/main_captain.dart').readAsStringSync(),
      contains('runTaxiCaptainAppBootstrap'),
    );
  });
}
