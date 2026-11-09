import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/customer/ui/maslaki_user_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('root shell exit delegates directly to the platform', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await exitMaslakiUserShell();

    expect(calls, hasLength(1));
    expect(calls.single.method, 'SystemNavigator.pop');
  });
}
