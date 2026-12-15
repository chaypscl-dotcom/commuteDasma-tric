import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/transit_models.dart';
import '../models/trip_models.dart';
import 'route_geometry.dart';

enum NavigationPhase {
  walkingToBoard,
  ridingJeepney,
  transferWalking,
  walkingToDestination,
  arrived,
}

class NavigationProgress {
  final RouteProjection projection;
  final double remainingMeters;
  final int paraAlertLevel;

  const NavigationProgress({
    required this.projection,
    required this.remainingMeters,
    required this.paraAlertLevel,
  });

  bool get isOnRoute => projection.distanceMeters <= 180;
}

class ActiveNavigationController {
  const ActiveNavigationController._();

  static const double paraAlertThresholdMeters = 300;
  static const double urgentParaThresholdMeters = 80;

  static NavigationPhase phaseForLeg(List<TripLeg> legs, int index) {
    final leg = legs[index];
    if (leg.mode == TransitMode.jeepney) {
      return NavigationPhase.ridingJeepney;
    }

    final hasPreviousRide = legs
        .take(index)
        .any((item) => item.mode == TransitMode.jeepney);
    final hasNextRide = legs
        .skip(index + 1)
        .any((item) => item.mode == TransitMode.jeepney);
    if (!hasPreviousRide) return NavigationPhase.walkingToBoard;
    if (hasNextRide) return NavigationPhase.transferWalking;
    return NavigationPhase.walkingToDestination;
  }

  static NavigationProgress? projectFix({
    required LatLng point,
    required List<LatLng> path,
    required double minimumPosition,
    required bool riding,
    double? paraPosition,
  }) {
    if (path.length < 2) return null;
    final projection = RouteGeometry.projectOntoRoute(
      point,
      path,
      minimumPosition: minimumPosition,
    );
    if (projection == null) return null;

    final targetPosition = riding
        ? paraPosition ?? (path.length - 1).toDouble()
        : (path.length - 1).toDouble();
    final remainingMeters = projection.routePosition >= targetPosition
        ? 0.0
        : RouteGeometry.distanceBetweenPositions(
            path,
            projection.routePosition,
            targetPosition,
          );
    final alertLevel = !riding || paraPosition == null
        ? 0
        : remainingMeters <= urgentParaThresholdMeters
        ? 2
        : remainingMeters <= paraAlertThresholdMeters
        ? 1
        : 0;
    return NavigationProgress(
      projection: projection,
      remainingMeters: math.max(0.0, remainingMeters),
      paraAlertLevel: alertLevel,
    );
  }
}
