import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/state/auth_controller.dart';

/// The «ألعاب مسلكي» banner on the home screen, as the admin set it
/// (backend `games/home-banner.js`).
@immutable
class HomeGamesBannerConfig {
  const HomeGamesBannerConfig({
    this.enabled = true,
    this.title = 'ألعاب مسلكي',
    this.subtitle = 'تحدّ أصدقائك وعيش المنافسة',
    this.badge = 'بطولة',
    this.date = '2026-11-30',
    this.color = 'emerald',
    this.game = 'all',
    this.eventId,
  });

  factory HomeGamesBannerConfig.fromJson(Map<String, dynamic> json) {
    const d = HomeGamesBannerConfig();
    String s(String key, String fallback) =>
        json[key] is String ? json[key] as String : fallback;
    return HomeGamesBannerConfig(
      enabled: json['enabled'] is bool ? json['enabled'] as bool : d.enabled,
      title: s('title', d.title),
      subtitle: s('subtitle', d.subtitle),
      badge: s('badge', d.badge),
      date: json.containsKey('date') ? json['date'] as String? : d.date,
      color: homeBannerColors.containsKey(json['color'])
          ? json['color'] as String
          : d.color,
      game: homeBannerGames.contains(json['game'])
          ? json['game'] as String
          : d.game,
      eventId: json['eventId'] is num ? (json['eventId'] as num).toInt() : null,
    );
  }

  final bool enabled;
  final String title;
  final String subtitle;
  final String badge;

  /// `YYYY-MM-DD`, or null for no date.
  final String? date;
  final String color;

  /// `all` opens the games page; otherwise that game (and [eventId]).
  final String game;
  final int? eventId;

  Color get tint => homeBannerColors[color] ?? homeBannerColors['emerald']!;

  /// The date as the banner shows it: 30-11-2026.
  String? get displayDate {
    final d = date;
    if (d == null || d.length < 10) return null;
    return '${d.substring(8, 10)}-${d.substring(5, 7)}-${d.substring(0, 4)}';
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'title': title,
    'subtitle': subtitle,
    'badge': badge,
    'date': date,
    'color': color,
    'game': game,
    'eventId': eventId,
  };

  HomeGamesBannerConfig copyWith({
    bool? enabled,
    String? title,
    String? subtitle,
    String? badge,
    String? Function()? date,
    String? color,
    String? game,
    int? Function()? eventId,
  }) => HomeGamesBannerConfig(
    enabled: enabled ?? this.enabled,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    badge: badge ?? this.badge,
    date: date == null ? this.date : date(),
    color: color ?? this.color,
    game: game ?? this.game,
    eventId: eventId == null ? this.eventId : eventId(),
  );
}

/// Ids match the backend; the colour is the band behind the texts.
const homeBannerColors = <String, Color>{
  'emerald': Color(0xFF174F3B),
  'navy': Color(0xFF14305C),
  'burgundy': Color(0xFF6B1A2A),
  'purple': Color(0xFF45226B),
  'gold': Color(0xFF7A5512),
  'black': Color(0xFF15181B),
};

const homeBannerColorNames = <String, String>{
  'emerald': 'زمردي',
  'navy': 'كحلي',
  'burgundy': 'عنابي',
  'purple': 'بنفسجي',
  'gold': 'ذهبي',
  'black': 'أسود',
};

const homeBannerGames = ['all', 'domino', 'chathab', 'knowledge'];

const homeBannerGameNames = <String, String>{
  'all': 'صفحة الألعاب',
  'domino': 'الدومينو',
  'chathab': 'چاي وچذب',
  'knowledge': 'خريطة المعرفة',
};

@immutable
class HomeGamesBannerState {
  const HomeGamesBannerState({required this.banner, this.canEdit = false});

  final HomeGamesBannerConfig banner;
  final bool canEdit;
}

class HomeBannerApi {
  const HomeBannerApi(this.dio);

  final Dio dio;

  Future<HomeGamesBannerState> load() async {
    final res = await dio.get<dynamic>('/api/games/home-banner');
    return _parse(res.data);
  }

  Future<HomeGamesBannerState> save(HomeGamesBannerConfig banner) async {
    final res = await dio.put<dynamic>(
      '/api/games/admin/home-banner',
      data: banner.toJson(),
    );
    return _parse(res.data);
  }

  static HomeGamesBannerState _parse(dynamic data) {
    final map = data is Map ? Map<String, dynamic>.from(data) : const {};
    final banner = map['banner'] is Map
        ? HomeGamesBannerConfig.fromJson(
            Map<String, dynamic>.from(map['banner'] as Map),
          )
        : const HomeGamesBannerConfig();
    return HomeGamesBannerState(
      banner: banner,
      canEdit: map['canEdit'] == true,
    );
  }
}

final homeBannerApiProvider = Provider<HomeBannerApi>(
  (ref) => HomeBannerApi(ref.read(dioClientProvider).dio),
);

/// The banner the home screen shows. Falls back to the shipped banner when
/// offline or before the backend knows the setting.
final homeGamesBannerProvider = FutureProvider<HomeGamesBannerState>((
  ref,
) async {
  try {
    return await ref.read(homeBannerApiProvider).load();
  } catch (_) {
    return const HomeGamesBannerState(banner: HomeGamesBannerConfig());
  }
});
