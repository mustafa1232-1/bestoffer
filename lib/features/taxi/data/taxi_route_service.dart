import 'package:dio/dio.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

class TaxiRoutePreview {
  const TaxiRoutePreview({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });

  final List<LatLng> points;
  final double distanceMeters;
  final int? durationSeconds;
}

class TaxiRouteService {
  TaxiRouteService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
              headers: {'User-Agent': 'MaslakiTaxi/1.0 (support@maslaki.app)'},
            ),
          );

  final Dio _dio;
  static const Distance _distance = Distance();

  double distanceMeters(LatLng from, LatLng to) {
    return _distance.as(LengthUnit.Meter, from, to);
  }

  double polylineDistanceMeters(List<LatLng> points) {
    if (points.length < 2) return 0;
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += distanceMeters(points[i - 1], points[i]);
    }
    return total;
  }

  Future<TaxiRoutePreview> fetchDrivingRoutePreview({
    required LatLng from,
    required LatLng to,
  }) async {
    final fallbackDistance = distanceMeters(from, to);
    final Response<dynamic> response;
    try {
      response = await _dio.get(
        'https://router.project-osrm.org/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        queryParameters: {
          'overview': 'full',
          'geometries': 'geojson',
          'steps': false,
          'alternatives': false,
        },
      );
    } catch (_) {
      // Timeout / offline / OSRM 5xx: never propagate as an exception that the
      // caller turns into a "route unavailable" dead-end. Degrade to the
      // straight-line estimate (already computed) so distance — and therefore
      // the fare estimate — is always available. Matches the malformed-response
      // branches below.
      return TaxiRoutePreview(
        points: [from, to],
        distanceMeters: fallbackDistance,
        durationSeconds: null,
      );
    }

    final data = response.data;
    if (data is! Map) {
      return TaxiRoutePreview(
        points: [from, to],
        distanceMeters: fallbackDistance,
        durationSeconds: null,
      );
    }

    final routes = data['routes'];
    if (routes is! List || routes.isEmpty) {
      return TaxiRoutePreview(
        points: [from, to],
        distanceMeters: fallbackDistance,
        durationSeconds: null,
      );
    }

    final first = routes.first;
    if (first is! Map) {
      return TaxiRoutePreview(
        points: [from, to],
        distanceMeters: fallbackDistance,
        durationSeconds: null,
      );
    }

    final geometry = first['geometry'];
    if (geometry is! Map) {
      return TaxiRoutePreview(
        points: [from, to],
        distanceMeters: fallbackDistance,
        durationSeconds: _toInt(first['duration']),
      );
    }

    final coordinates = geometry['coordinates'];
    if (coordinates is! List) {
      return TaxiRoutePreview(
        points: [from, to],
        distanceMeters: _toDouble(first['distance']) ?? fallbackDistance,
        durationSeconds: _toInt(first['duration']),
      );
    }

    final points = <LatLng>[];
    for (final item in coordinates) {
      if (item is! List || item.length < 2) continue;
      final lng = _toDouble(item[0]);
      final lat = _toDouble(item[1]);
      if (lat == null || lng == null) continue;
      points.add(LatLng(lat, lng));
    }

    final resolvedPoints = points.length < 2 ? <LatLng>[from, to] : points;
    return TaxiRoutePreview(
      points: resolvedPoints,
      distanceMeters:
          _toDouble(first['distance']) ??
          polylineDistanceMeters(resolvedPoints),
      durationSeconds: _toInt(first['duration']),
    );
  }

  Future<List<LatLng>> fetchDrivingRoute({
    required LatLng from,
    required LatLng to,
  }) async {
    final preview = await fetchDrivingRoutePreview(from: from, to: to);
    return preview.points;
  }

  Future<void> openWazeNavigation(LatLng destination) async {
    final appUri = buildWazeAppUri(destination);
    if (await canLaunchUrl(appUri) &&
        await launchUrl(appUri, mode: LaunchMode.externalApplication)) {
      return;
    }

    final wazeWeb = buildWazeWebUri(destination);
    if (await canLaunchUrl(wazeWeb) &&
        await launchUrl(wazeWeb, mode: LaunchMode.externalApplication)) {
      return;
    }

    final googleFallback = buildGoogleMapsUri(destination);
    if (await canLaunchUrl(googleFallback) &&
        await launchUrl(googleFallback, mode: LaunchMode.externalApplication)) {
      return;
    }

    throw Exception('NO_MAP_APP');
  }

  Uri buildWazeAppUri(LatLng destination) {
    return Uri.parse(
      'waze://?ll=${destination.latitude},${destination.longitude}&navigate=yes',
    );
  }

  Uri buildWazeWebUri(LatLng destination) {
    return Uri.parse(
      'https://waze.com/ul?ll=${destination.latitude},${destination.longitude}&navigate=yes',
    );
  }

  Uri buildGoogleMapsUri(LatLng destination) {
    return Uri.parse(
      'https://www.google.com/maps/search/?api=1&query='
      '${destination.latitude},${destination.longitude}',
    );
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value');
  }

  int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse('$value');
  }
}
