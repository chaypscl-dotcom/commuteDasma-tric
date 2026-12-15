import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'route_geometry.dart';

typedef OfflineWalkingRouteResolver = Future<WalkingRouteResult?> Function(
  LatLng start,
  LatLng end,
);

class WalkingRouteResult {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final bool isEstimatedStreetPath;

  WalkingRouteResult({
    required List<LatLng> points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.isEstimatedStreetPath,
  }) : points = List.unmodifiable(points);

  WalkingRouteResult withEndpoints(LatLng start, LatLng end) {
    if (points.length < 2) return this;
    final adjusted = [...points];
    adjusted[0] = start;
    adjusted[adjusted.length - 1] = end;
    return WalkingRouteResult(
      points: adjusted,
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      isEstimatedStreetPath: isEstimatedStreetPath,
    );
  }
}

class WalkingRouteService {
  static const double offlineDetourFactor = 1.3;
  static const double walkingMetersPerSecond = 1.25;
  static const int _maximumConcurrentRequests = 4;
  static const Duration _requestTimeout = Duration(seconds: 4);

  static final WalkingRouteService shared = WalkingRouteService._(
    http.Client(),
    Uri.parse(
      const String.fromEnvironment(
        'WALKING_ROUTER_BASE_URL',
        defaultValue: 'https://routing.openstreetmap.de/routed-foot',
      ),
    ),
    null,
  );

  final http.Client _client;
  final Uri _endpoint;
  final OfflineWalkingRouteResolver? _offlineResolver;
  final Map<String, WalkingRouteResult> _cache = {};
  final Map<String, Future<WalkingRouteResult>> _inFlight = {};
  final List<Completer<void>> _waitingRequests = [];
  int _activeRequests = 0;
  DateTime? _routerUnavailableUntil;

  WalkingRouteService({
    http.Client? client,
    Uri? endpoint,
    OfflineWalkingRouteResolver? offlineResolver,
  }) : this._(
         client ?? http.Client(),
         endpoint ??
             Uri.parse(
               const String.fromEnvironment(
                 'WALKING_ROUTER_BASE_URL',
                 defaultValue: 'https://routing.openstreetmap.de/routed-foot',
               ),
             ),
         offlineResolver,
       );

  WalkingRouteService._(this._client, this._endpoint, this._offlineResolver);

  Future<WalkingRouteResult> route(LatLng start, LatLng end) async {
    final key = _cacheKey(start, end);
    final cached = _cache[key];
    if (cached != null) return cached.withEndpoints(start, end);

    final pending = _inFlight.putIfAbsent(key, () => _resolve(start, end));
    try {
      final result = await pending;
      return result.withEndpoints(start, end);
    } finally {
      if (identical(_inFlight[key], pending)) _inFlight.remove(key);
    }
  }

  Future<WalkingRouteResult> _resolve(LatLng start, LatLng end) async {
    final unavailableUntil = _routerUnavailableUntil;
    if (unavailableUntil == null ||
        !DateTime.now().isBefore(unavailableUntil)) {
      try {
        final result = await _fetchPedestrianRoute(start, end);
        _cache[_cacheKey(start, end)] = result;
        return result;
      } on TimeoutException catch (error) {
        _markRouterUnavailable();
        debugPrint(
          'Pedestrian route request timed out; using offline fallback: $error',
        );
      } on http.ClientException catch (error) {
        _markRouterUnavailable();
        debugPrint(
          'Pedestrian router is unavailable; using offline fallback: $error',
        );
      } on WalkingRouteException catch (error) {
        if (error.retryable) _markRouterUnavailable();
        debugPrint(
          'Pedestrian route request failed; trying offline fallback: $error',
        );
      } on Exception catch (error) {
        debugPrint(
          'Pedestrian route request failed; trying offline fallback: $error',
        );
      }
    }

    if (_offlineResolver != null) {
      try {
        final result = await _offlineResolver(start, end);
        if (result != null && result.points.length >= 2) {
          _cache[_cacheKey(start, end)] = result;
          return result;
        }
      } on Exception catch (error) {
        debugPrint('Offline walking graph failed; using estimate: $error');
      }
    }

    final result = estimatedStreetPath(start, end);
    _cache[_cacheKey(start, end)] = result;
    return result;
  }

  Future<WalkingRouteResult> _fetchPedestrianRoute(
    LatLng start,
    LatLng end,
  ) async {
    final endpoint = _endpoint.toString().replaceFirst(RegExp(r'/$'), '');
    final uri =
        Uri.parse(
          '$endpoint/route/v1/driving/'
          '${start.longitude},${start.latitude};${end.longitude},${end.latitude}',
        ).replace(
          queryParameters: const {
            'overview': 'full',
            'geometries': 'geojson',
            'steps': 'false',
          },
        );

    await _acquireRequestSlot();
    try {
      final unavailableUntil = _routerUnavailableUntil;
      if (unavailableUntil != null &&
          DateTime.now().isBefore(unavailableUntil)) {
        throw const WalkingRouteException(
          'Pedestrian router is temporarily unavailable.',
        );
      }
      final response = await _client
          .get(
            uri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'CommuteDasma/1.0',
            },
          )
          .timeout(_requestTimeout);
      if (response.statusCode != 200) {
        throw WalkingRouteException(
          'Pedestrian router returned HTTP ${response.statusCode}.',
          retryable: response.statusCode == 429 || response.statusCode >= 500,
        );
      }

      final payload = jsonDecode(response.body);
      if (payload is! Map<String, dynamic> ||
          payload['code'] != 'Ok' ||
          payload['routes'] is! List ||
          (payload['routes'] as List).isEmpty) {
        throw const WalkingRouteException(
          'Pedestrian router returned no walkable route.',
        );
      }
      final route = (payload['routes'] as List).first;
      if (route is! Map<String, dynamic> ||
          route['distance'] is! num ||
          route['duration'] is! num ||
          route['geometry'] is! Map<String, dynamic> ||
          (route['geometry'] as Map<String, dynamic>)['coordinates'] is! List) {
        throw const WalkingRouteException(
          'Pedestrian router returned an invalid route.',
        );
      }

      final coordinates =
          (route['geometry'] as Map<String, dynamic>)['coordinates'] as List;
      final points = <LatLng>[];
      for (final coordinate in coordinates) {
        if (coordinate is! List ||
            coordinate.length < 2 ||
            coordinate[0] is! num ||
            coordinate[1] is! num) {
          throw const WalkingRouteException(
            'Pedestrian router returned invalid coordinates.',
          );
        }
        points.add(
          LatLng(
            (coordinate[1] as num).toDouble(),
            (coordinate[0] as num).toDouble(),
          ),
        );
      }
      if (points.length < 2) {
        throw const WalkingRouteException(
          'Pedestrian router returned an incomplete path.',
        );
      }

      return WalkingRouteResult(
        points: points,
        distanceMeters: (route['distance'] as num).toDouble(),
        durationSeconds: (route['duration'] as num).toDouble(),
        isEstimatedStreetPath: false,
      );
    } finally {
      _releaseRequestSlot();
    }
  }

  void _markRouterUnavailable() {
    _routerUnavailableUntil = DateTime.now().add(const Duration(seconds: 30));
  }

  Future<void> _acquireRequestSlot() async {
    if (_activeRequests < _maximumConcurrentRequests) {
      _activeRequests++;
      return;
    }
    final waiter = Completer<void>();
    _waitingRequests.add(waiter);
    await waiter.future;
  }

  void _releaseRequestSlot() {
    if (_waitingRequests.isNotEmpty) {
      _waitingRequests.removeAt(0).complete();
    } else {
      _activeRequests--;
    }
  }

  static WalkingRouteResult estimatedStreetPath(
    LatLng start,
    LatLng end, {
    double detourFactor = offlineDetourFactor,
  }) {
    const distance = Distance();
    final directMeters = distance.as(LengthUnit.Meter, start, end);
    if (directMeters < 0.5) {
      return WalkingRouteResult(
        points: [start, end],
        distanceMeters: directMeters,
        durationSeconds: directMeters / walkingMetersPerSecond,
        isEstimatedStreetPath: true,
      );
    }

    final factor = math.max(1.0, detourFactor);
    final latitudeScale = 111320.0;
    final longitudeScale =
        latitudeScale *
        math.cos((start.latitude + end.latitude) / 2 * math.pi / 180);
    final dx = (end.longitude - start.longitude) * longitudeScale;
    final dy = (end.latitude - start.latitude) * latitudeScale;
    final length = math.sqrt(dx * dx + dy * dy);
    final offset = length / 2 * math.sqrt(factor * factor - 1);
    final midpoint = LatLng(
      (start.latitude + end.latitude) / 2 +
          (-dy / length) * offset / latitudeScale,
      (start.longitude + end.longitude) / 2 +
          (dx / length) * offset / longitudeScale,
    );
    final points = <LatLng>[start, midpoint, end];
    final pathMeters = RouteGeometry.measure(points);

    return WalkingRouteResult(
      points: points,
      distanceMeters: math.max(directMeters * factor, pathMeters),
      durationSeconds:
          math.max(directMeters * factor, pathMeters) / walkingMetersPerSecond,
      isEstimatedStreetPath: true,
    );
  }

  static String _cacheKey(LatLng start, LatLng end) {
    String coordinate(LatLng point) =>
        '${point.latitude.toStringAsFixed(5)},'
        '${point.longitude.toStringAsFixed(5)}';
    return '${coordinate(start)}>${coordinate(end)}';
  }
}

class WalkingRouteException implements Exception {
  final String message;
  final bool retryable;

  const WalkingRouteException(this.message, {this.retryable = false});

  @override
  String toString() => message;
}
