import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

class RouteProjection {
  final LatLng point;
  final int segmentIndex;
  final double segmentFraction;
  final double routePosition;
  final double distanceMeters;
  final double distanceAlongMeters;

  const RouteProjection({
    required this.point,
    required this.segmentIndex,
    required this.segmentFraction,
    required this.routePosition,
    required this.distanceMeters,
    required this.distanceAlongMeters,
  });
}

class RouteGeometry {
  const RouteGeometry._();

  static const Distance _distance = Distance();
  static const double _metersPerLatitudeDegree = 111320;

  static RouteProjection closestPointOnSegment(
    LatLng target,
    LatLng start,
    LatLng end, {
    int segmentIndex = 0,
    double distanceAlongBeforeSegmentMeters = 0,
  }) {
    final latitudeScale = _metersPerLatitudeDegree;
    final longitudeScale =
        latitudeScale * math.cos(target.latitude * math.pi / 180);
    final dx = (end.longitude - start.longitude) * longitudeScale;
    final dy = (end.latitude - start.latitude) * latitudeScale;
    final px = (target.longitude - start.longitude) * longitudeScale;
    final py = (target.latitude - start.latitude) * latitudeScale;
    final lengthSquared = dx * dx + dy * dy;
    final fraction = lengthSquared == 0
        ? 0.0
        : ((px * dx + py * dy) / lengthSquared).clamp(0.0, 1.0);
    final point = _interpolate(start, end, fraction);
    final segmentLength = _distance.as(LengthUnit.Meter, start, end);

    return RouteProjection(
      point: point,
      segmentIndex: segmentIndex,
      segmentFraction: fraction,
      routePosition: segmentIndex + fraction,
      distanceMeters: _distance.as(LengthUnit.Meter, target, point),
      distanceAlongMeters:
          distanceAlongBeforeSegmentMeters + segmentLength * fraction,
    );
  }

  static RouteProjection? projectOntoRoute(
    LatLng target,
    List<LatLng> route, {
    double minimumPosition = 0,
  }) {
    if (route.length < 2) return null;
    final lastPosition = (route.length - 1).toDouble();
    final minimum = minimumPosition.clamp(0.0, lastPosition);
    var distanceBefore = 0.0;
    RouteProjection? nearest;

    for (var i = 0; i < route.length - 1; i++) {
      final start = route[i];
      final end = route[i + 1];
      final segmentLength = _distance.as(LengthUnit.Meter, start, end);
      if (i + 1 < minimum) {
        distanceBefore += segmentLength;
        continue;
      }

      final minimumFraction = (minimum - i).clamp(0.0, 1.0);
      final clippedStart = _interpolate(start, end, minimumFraction);
      final clippedProjection = closestPointOnSegment(
        target,
        clippedStart,
        end,
        segmentIndex: i,
        distanceAlongBeforeSegmentMeters: distanceBefore,
      );
      final fraction =
          minimumFraction +
          clippedProjection.segmentFraction * (1 - minimumFraction);
      final point = _interpolate(start, end, fraction);
      final candidate = RouteProjection(
        point: point,
        segmentIndex: i,
        segmentFraction: fraction,
        routePosition: i + fraction,
        distanceMeters: _distance.as(LengthUnit.Meter, target, point),
        distanceAlongMeters: distanceBefore + segmentLength * fraction,
      );
      if (nearest == null ||
          candidate.distanceMeters < nearest.distanceMeters) {
        nearest = candidate;
      }
      distanceBefore += segmentLength;
    }

    return nearest;
  }

  static List<LatLng> densify(
    List<LatLng> path, {
    double maximumSegmentMeters = 12,
  }) {
    if (path.length < 2 || maximumSegmentMeters <= 0) {
      return List.unmodifiable(path);
    }

    final dense = <LatLng>[path.first];
    for (var i = 0; i < path.length - 1; i++) {
      final start = path[i];
      final end = path[i + 1];
      final segmentLength = _distance.as(LengthUnit.Meter, start, end);
      final pieces = math.max(1, (segmentLength / maximumSegmentMeters).ceil());
      for (var piece = 1; piece <= pieces; piece++) {
        dense.add(_interpolate(start, end, piece / pieces));
      }
    }
    return List.unmodifiable(dense);
  }

  static double measure(List<LatLng> path) {
    var meters = 0.0;
    for (var i = 0; i < path.length - 1; i++) {
      meters += _distance.as(LengthUnit.Meter, path[i], path[i + 1]);
    }
    return meters;
  }

  static double distanceAlongRoute(List<LatLng> route, double position) {
    if (route.length < 2) return 0;
    final clamped = position.clamp(0.0, (route.length - 1).toDouble());
    var meters = 0.0;
    for (var i = 0; i < route.length - 1; i++) {
      final fraction = (clamped - i).clamp(0.0, 1.0);
      meters +=
          _distance.as(LengthUnit.Meter, route[i], route[i + 1]) * fraction;
      if (fraction < 1) break;
    }
    return meters;
  }

  static double distanceBetweenPositions(
    List<LatLng> route,
    double startPosition,
    double endPosition,
  ) {
    return (distanceAlongRoute(route, endPosition) -
            distanceAlongRoute(route, startPosition))
        .abs();
  }

  static double positionAtDistance(
    List<LatLng> route,
    double startPosition,
    double distanceMeters,
  ) {
    if (route.length < 2) return 0;
    final lastPosition = (route.length - 1).toDouble();
    final start = startPosition.clamp(0.0, lastPosition);
    final targetMeters = (distanceAlongRoute(route, start) + distanceMeters)
        .clamp(0.0, measure(route));
    var distanceBefore = 0.0;
    for (var i = 0; i < route.length - 1; i++) {
      final segmentLength = _distance.as(
        LengthUnit.Meter,
        route[i],
        route[i + 1],
      );
      if (targetMeters <= distanceBefore + segmentLength ||
          i == route.length - 2) {
        final fraction = segmentLength == 0
            ? 0.0
            : ((targetMeters - distanceBefore) / segmentLength).clamp(0.0, 1.0);
        return i + fraction;
      }
      distanceBefore += segmentLength;
    }
    return lastPosition;
  }

  static LatLng pointAtPosition(List<LatLng> route, double position) {
    if (route.isEmpty) {
      throw ArgumentError.value(route, 'route', 'must not be empty');
    }
    if (route.length == 1) return route.first;
    final clamped = position.clamp(0.0, (route.length - 1).toDouble());
    final index = clamped.floor();
    if (index >= route.length - 1) return route.last;
    return _interpolate(route[index], route[index + 1], clamped - index);
  }

  static List<LatLng> slice(
    List<LatLng> route,
    double startPosition,
    double endPosition,
  ) {
    if (route.length < 2 || endPosition < startPosition) return const [];
    final start = startPosition.clamp(0.0, (route.length - 1).toDouble());
    final end = endPosition.clamp(0.0, (route.length - 1).toDouble());
    if (end < start) return const [];

    final path = <LatLng>[pointAtPosition(route, start)];
    for (var i = start.floor() + 1; i <= end.floor(); i++) {
      if (i < route.length && route[i] != path.last) path.add(route[i]);
    }
    final endpoint = pointAtPosition(route, end);
    if (endpoint != path.last) path.add(endpoint);
    return List.unmodifiable(path);
  }

  static LatLng _interpolate(LatLng start, LatLng end, double fraction) {
    return LatLng(
      start.latitude + (end.latitude - start.latitude) * fraction,
      start.longitude + (end.longitude - start.longitude) * fraction,
    );
  }
}
