import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/core/platform/ios_store_policy.dart';
import 'package:maslaki/l10n/app_localizations.dart';
import 'package:maslaki/features/social_v3/composer/post_composer_v3.dart';
import 'package:maslaki/features/social_v3/composer/reel_composer_v3.dart';
import 'package:maslaki/features/social_v3/composer/reel_gallery_entry_v3.dart';
import 'package:maslaki/features/social_v3/composer/social_create_selector_v3.dart';
import 'package:maslaki/features/social_v3/composer/story_composer_source.dart';
import 'package:maslaki/features/social_v3/composer/story_composer_v3.dart';
import 'package:maslaki/features/auth/state/auth_controller.dart';
import 'package:maslaki/features/notifications/data/notifications_api.dart';
import 'package:maslaki/features/notifications/state/notifications_controller.dart';
import 'package:maslaki/features/social/data/social_api.dart';
import 'package:maslaki/features/social/state/social_controller.dart';
import 'package:maslaki/features/social/ui/social_feed_screen.dart';
import 'package:maslaki/features/social/ui/widgets/basmaya_shell_bars.dart';
import 'package:maslaki/features/social_v3/pickers/social_media_picker_v3.dart';
import 'package:maslaki/features/social_v3/reels/social_reels_screen_v3.dart';

import 'package:dio/dio.dart';
import 'package:maslaki/features/social_v3/capabilities/social_capabilities.dart';
import 'package:maslaki/features/social_v3/capabilities/social_capabilities_api.dart';
import 'package:maslaki/features/social_v3/capabilities/social_capabilities_controller.dart';

import 'reels_v3_fixtures.dart';

class _FakeCapsApi extends SocialCapabilitiesApi {
  _FakeCapsApi(this.caps) : super(Dio());
  final SocialCapabilities caps;
  @override
  Future<SocialCapabilities> fetch() async => caps;
}

class _FakeSocialApi extends SocialApi {
  _FakeSocialApi() : super(Dio());

  @override
  Future<Map<String, dynamic>> getUserRelation(int userId) async {
    return <String, dynamic>{
      'relation': <String, dynamic>{'state': 'none'},
    };
  }
}

class _FakeNotificationsApi extends NotificationsApi {
  _FakeNotificationsApi() : super(Dio());

  @override
  Future<List<dynamic>> list({bool unreadOnly = false, int limit = 50}) async =>
      const <dynamic>[];

  @override
  Future<int> unreadCount() async => 0;

  @override
  Stream<NotificationLiveEvent> streamEvents({
    int? lastEventId,
    String channel = 'notifications',
  }) => const Stream<NotificationLiveEvent>.empty();
}

class _AuthedAuthController extends AuthController {
  _AuthedAuthController(super.ref) {
    state = const AuthState(token: 'token');
  }
}

class _GuestAuthController extends AuthController {
  _GuestAuthController(super.ref) {
    state = const AuthState(guestMode: true);
  }
}

class _EmptySocialController extends SocialController {
  _EmptySocialController(super.ref);

  @override
  Future<void> bootstrap({bool force = false}) async {
    state = state.copyWith(loadingPosts: false, loadingStories: false);
  }

  @override
  Future<void> loadStories({bool silent = false}) async {
    state = state.copyWith(loadingStories: false, stories: const []);
  }

  @override
  Future<void> loadPosts({
    bool refresh = false,
    String? kind,
    bool silent = false,
  }) async {
    state = state.copyWith(
      loadingPosts: false,
      loadingMorePosts: false,
      posts: const [],
      activeKind: kind ?? state.activeKind,
      activeKindTouched: true,
      nextPostsCursor: null,
      nextPostsCursorTouched: true,
    );
  }

  @override
  Future<void> loadThreads({bool silent = false}) async {
    state = state.copyWith(loadingThreads: false, threads: const []);
  }

  @override
  Future<void> setActiveKind(String? kind) async {
    state = state.copyWith(
      activeKind: kind,
      activeKindTouched: true,
      posts: const [],
      nextPostsCursor: null,
      nextPostsCursorTouched: true,
    );
  }
}

Future<void> _pumpButtonWithCaps(
  WidgetTester tester, {
  required SocialCapabilities caps,
  required Future<void> Function(BuildContext) onTap,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        socialCapabilitiesApiProvider.overrideWithValue(_FakeCapsApi(caps)),
        socialApiProvider.overrideWithValue(_FakeSocialApi()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () => onTap(ctx),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

const _video = PickedSocialMedia(
  path: '/tmp/r.mp4',
  name: 'r.mp4',
  mimeType: 'video/mp4',
  sizeBytes: 1024,
  type: PickedMediaType.video,
);
const _image = PickedSocialMedia(
  path: '/tmp/p.jpg',
  name: 'p.jpg',
  mimeType: 'image/jpeg',
  sizeBytes: 512,
  type: PickedMediaType.image,
);

/// Fake native picker (overrides the platform methods).
class _FakePicker extends SocialMediaPickerV3 {
  _FakePicker({
    this.video,
    this.single,
    this.multi = const [],
    this.throwOnReel = false,
  });
  final PickedSocialMedia? video;
  final PickedSocialMedia? single;
  final List<PickedSocialMedia> multi;
  final bool throwOnReel;
  @override
  Future<PickedSocialMedia?> pickReelVideo() async {
    if (throwOnReel) {
      throw const SocialPickerException('pickReelVideo', 'denied');
    }
    return video;
  }

  @override
  Future<PickedSocialMedia?> pickStoryImage() async => single;
  @override
  Future<PickedSocialMedia?> pickStoryVideo() async => video;
  @override
  Future<PickedSocialMedia?> pickStoryImageOrVideo() async => single;
  @override
  Future<List<PickedSocialMedia>> pickMultiplePostMedia() async => multi;
}

Future<void> _pumpButton(
  WidgetTester tester,
  Future<void> Function(BuildContext) onTap,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(_AuthedAuthController.new),
        socialApiProvider.overrideWithValue(_FakeSocialApi()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () => onTap(ctx),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  // Fixed pumps (not pumpAndSettle) — image placeholders spin indefinitely on
  // fake file paths; we only need the pushed route to be present.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  // These features are switched off in the app; test them as switched on.
  setUp(() => debugSwitchedOffFeaturesOverride = true);
  tearDown(() => debugSwitchedOffFeaturesOverride = null);

  testWidgets('Create Reel entry → ReelComposerV3', (tester) async {
    await _pumpButton(
      tester,
      (ctx) => openReelComposerV3(ctx, picker: _FakePicker(video: _video)),
    );
    expect(find.byType(ReelComposerV3), findsOneWidget);
  });

  testWidgets('Create Reel guest shows auth sheet instead of composer', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_GuestAuthController.new),
          socialApiProvider.overrideWithValue(_FakeSocialApi()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () =>
                    openReelComposerV3(ctx, picker: _FakePicker(video: _video)),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(ReelComposerV3), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('Create Reel picker cancel returns without error', (
    tester,
  ) async {
    await _pumpButton(
      tester,
      (ctx) => openReelComposerV3(ctx, picker: _FakePicker()),
    );
    expect(find.byType(ReelComposerV3), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Create Reel rejects non-video picker output', (tester) async {
    await _pumpButton(
      tester,
      (ctx) => openReelComposerV3(ctx, picker: _FakePicker(video: _image)),
    );
    expect(find.byType(ReelComposerV3), findsNothing);
    expect(find.text('اختر فيديو فقط لإنشاء الريل.'), findsOneWidget);
  });

  testWidgets('Create Reel hides raw picker platform errors', (tester) async {
    await _pumpButton(
      tester,
      (ctx) => openReelComposerV3(ctx, picker: _FakePicker(throwOnReel: true)),
    );
    expect(find.byType(ReelComposerV3), findsNothing);
    expect(find.textContaining('تعذر فتح معرض الفيديو'), findsOneWidget);
    expect(find.textContaining('SocialPickerException'), findsNothing);
    expect(find.textContaining('PlatformException'), findsNothing);
  });

  testWidgets('Create Story entry → StoryComposerV3', (tester) async {
    await _pumpButton(
      tester,
      (ctx) => openStoryComposerV3FromGallery(
        ctx,
        picker: _FakePicker(single: _image),
      ),
    );
    await tester.tap(find.text('صورة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(StoryComposerV3), findsOneWidget);
  });

  testWidgets('Create Post entry → PostComposerV3', (tester) async {
    await _pumpButton(
      tester,
      (ctx) =>
          openPostComposerV3(ctx, picker: _FakePicker(multi: [_image, _image])),
    );
    expect(find.byType(PostComposerV3), findsOneWidget);
  });

  testWidgets('Add Reel to Story → StoryComposerV3 with SharedReelSource', (
    tester,
  ) async {
    await _pumpButton(
      tester,
      (ctx) => openStoryComposerV3WithReel(
        ctx,
        reel: const SharedReelSource(
          reelId: 1,
          originalOwnerId: 2,
          playbackUrl: null,
          thumbnailUrl: 'https://x/t.jpg',
          posterUrl: null,
          width: 1080,
          height: 1920,
          caption: '',
          available: true,
        ),
      ),
    );
    final composer = tester.widget<StoryComposerV3>(
      find.byType(StoryComposerV3),
    );
    expect(composer.source.kind, StorySourceKind.sharedReel);
  });

  testWidgets(
    '§3 unsupported scoped: shows confirmation dialog, no composer yet',
    (tester) async {
      await _pumpButtonWithCaps(
        tester,
        caps: SocialCapabilities.failClosed,
        onTap: (ctx) => openStoryComposerV3Scoped(
          ctx,
          scopeType: 'building',
          scopeCode: 'B12',
          picker: _FakePicker(single: _image),
        ),
      );
      // The confirmation dialog appears; NO composer opens before confirmation.
      expect(find.text('القصص المخصصة غير متاحة حالياً'), findsOneWidget);
      expect(find.text('إنشاء قصة عامة'), findsOneWidget);
      expect(find.byType(StoryComposerV3), findsNothing);
    },
  );

  testWidgets('§3 unsupported scoped: Cancel opens nothing', (tester) async {
    await _pumpButtonWithCaps(
      tester,
      caps: SocialCapabilities.failClosed,
      onTap: (ctx) => openStoryComposerV3Scoped(
        ctx,
        scopeType: 'building',
        scopeCode: 'B12',
        picker: _FakePicker(single: _image),
      ),
    );
    await tester.tap(find.text('إلغاء'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(StoryComposerV3), findsNothing);
  });

  testWidgets(
    '§3 unsupported scoped: explicit "global" opens global composer with label',
    (tester) async {
      await _pumpButtonWithCaps(
        tester,
        caps: SocialCapabilities.failClosed,
        onTap: (ctx) => openStoryComposerV3Scoped(
          ctx,
          scopeType: 'building',
          scopeCode: 'B12',
          picker: _FakePicker(single: _image),
        ),
      );
      await tester.tap(find.text('إنشاء قصة عامة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('صورة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      final composer = tester.widget<StoryComposerV3>(
        find.byType(StoryComposerV3),
      );
      expect(composer.scope.scope, StoryAudienceScope.global);
      // The global audience label is visible.
      expect(find.text('الجمهور: جميع المستخدمين'), findsOneWidget);
    },
  );

  testWidgets('Scoped community Story: capability supported → locked scope', (
    tester,
  ) async {
    await _pumpButtonWithCaps(
      tester,
      caps: const SocialCapabilities(
        storyAudienceScope: StoryAudienceScopeCapability(
          supported: true,
          supportedTypes: ['global', 'building'],
          officialStoriesSupported: false,
          version: 1,
          reason: 'ENABLED',
        ),
      ),
      onTap: (ctx) => openStoryComposerV3Scoped(
        ctx,
        scopeType: 'building',
        scopeCode: 'B12',
        label: 'المبنى B12',
        picker: _FakePicker(single: _image),
      ),
    );
    await tester.tap(find.text('صورة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    final composer = tester.widget<StoryComposerV3>(
      find.byType(StoryComposerV3),
    );
    expect(composer.scope.scope, StoryAudienceScope.building);
    expect(composer.scope.locked, isTrue);
  });

  testWidgets('Merchant review → PostComposerV3 in review mode', (
    tester,
  ) async {
    await _pumpButton(
      tester,
      (ctx) => openPostComposerV3Review(
        ctx,
        review: const MerchantReviewDraft(
          merchantId: 3,
          merchantName: 'سوبر ماركت',
        ),
      ),
    );
    final composer = tester.widget<PostComposerV3>(find.byType(PostComposerV3));
    expect(composer.mode, PostComposerMode.merchantReview);
    expect(composer.review?.merchantId, 3);
    expect(find.text('تقييم متجر'), findsOneWidget);
  });

  testWidgets('create selector lists Post / Story / Reel / Store review', (
    tester,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    // ignore: unawaited_futures
    showSocialCreateSelectorV3(ctx);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Post'), findsOneWidget);
    expect(find.text('Story'), findsOneWidget);
    expect(find.text('Reel'), findsOneWidget);
    expect(find.text('Store review'), findsOneWidget);
  });

  testWidgets('full-screen Reels route renders NO floating Create button', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [socialApiProvider.overrideWithValue(_FakeSocialApi())],
        child: MediaQuery(
          data: const MediaQueryData(size: Size(393, 852)),
          child: MaterialApp(
            home: SocialReelsScreenV3(
              reels: fakeReels(1),
              coordinatorFactory: fakeCoordinator,
              onCreate: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.floatingActionButton, isNull);
  });

  testWidgets('empty Reels route exposes Create Reel button', (tester) async {
    var created = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_AuthedAuthController.new),
          socialApiProvider.overrideWithValue(_FakeSocialApi()),
        ],
        child: MediaQuery(
          data: const MediaQueryData(size: Size(393, 852)),
          child: MaterialApp(
            home: SocialReelsScreenV3(
              reels: const [],
              coordinatorFactory: fakeCoordinator,
              onCreate: () => created++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('إنشاء ريل'), findsOneWidget);
    await tester.tap(find.text('إنشاء ريل'));
    await tester.pump();
    expect(created, 1);
  });

  testWidgets('social feed reels filter exposes direct Create Reel action', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_AuthedAuthController.new),
          socialApiProvider.overrideWithValue(_FakeSocialApi()),
          socialControllerProvider.overrideWith(_EmptySocialController.new),
          notificationsApiProvider.overrideWithValue(_FakeNotificationsApi()),
          basmayaScopeCodesProvider.overrideWith(
            (ref) async => const BasmayaScopeCodes(
              blockScopeCode: null,
              compoundScopeCode: null,
              buildingScopeCode: null,
            ),
          ),
        ],
        child: MediaQuery(
          data: const MediaQueryData(size: Size(393, 852)),
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: SocialFeedScreen(
              openReelComposer: (_) async {
                opened++;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('ريلز'));
    await tester.pump();
    expect(find.text('إنشاء ريل'), findsWidgets);
    await tester.tap(find.text('إنشاء ريل').first);
    await tester.pump();
    expect(opened, 1);
  });

  test('reel idempotency key is generated once per composer controller', () {
    final first = createReelIdempotencyKey(_video);
    final second = createReelIdempotencyKey(_video);
    expect(first, startsWith('reel-'));
    expect(second, startsWith('reel-'));
    expect(first, isNot(second));
  });

  test(
    'Map<dynamic,dynamic> style remains accepted by reel validation route',
    () {
      expect(validatePickedReelVideo(_video), isNull);
      expect(validatePickedReelVideo(_image), 'اختر فيديو فقط لإنشاء الريل.');
    },
  );
}
