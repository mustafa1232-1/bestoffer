import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maslaki/features/customer/ui/home_games_banner.dart';
import 'package:maslaki/features/games/data/home_banner_api.dart';
import 'package:maslaki/l10n/app_localizations.dart';

void main() {
  testWidgets(
    'games promotion is readable, accessible and tappable on a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opened = false;
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData(fontFamily: 'TajawalLocal'),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(14),
                  child: HomeGamesBanner(onTap: () => opened = true),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('ألعاب مسلكي', findRichText: true), findsOneWidget);
        expect(find.text('تحدّ أصدقائك وعيش المنافسة'), findsOneWidget);
        expect(find.text('30-11-2026'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(HomeGamesBanner));
        expect(opened, isTrue);
      }
    },
  );

  testWidgets('the admin banner shows its own texts, date and edit pencil', (
    tester,
  ) async {
    var edited = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HomeGamesBanner(
            onTap: () {},
            onEdit: () => edited = true,
            config: const HomeGamesBannerConfig(
              title: 'بطولة الدومينو',
              subtitle: 'فرق 2 ضد 2',
              badge: 'الجمعة',
              date: '2026-12-05',
              color: 'navy',
              game: 'domino',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('بطولة الدومينو', findRichText: true), findsOneWidget);
    expect(find.text('05-12-2026'), findsOneWidget);
    expect(find.text('الجمعة'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-games-banner-edit')));
    expect(edited, isTrue);
    // No date: no date pill.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeGamesBanner(
            onTap: () {},
            config: const HomeGamesBannerConfig(date: null),
          ),
        ),
      ),
    );
    expect(find.text('30-11-2026'), findsNothing);
    expect(
      HomeGamesBannerConfig.fromJson(const {'color': 'pink', 'game': 'x'})
          .color,
      'emerald',
    );
  });
}
