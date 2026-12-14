import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../models/transit_models.dart';
import '../models/jeepney_route_model.dart';

class _RoutingParams {
  final LatLng from;
  final LatLng to;
  final List<JeepneyFeature> features;

  _RoutingParams({
    required this.from,
    required this.to,
    required this.features,
  });
}

class JeepneyRoutingService {
  final List<JeepneyFeature> _allFeatures = [];

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  static const List<String> routeFiles = [
    'DBB_C_to_DBB_1.geojson',
    'GMA_to_Paliparan.geojson',
    'Paliparan_to_Bayan.geojson',
    'DBB_C_to_Bayan_via_Kadiwa.geojson',
    'DBB_F_to_Bayan_via_Kadiwa.geojson',
    'SM_Pala_Pala_to_Paliparan.geojson',
    'SILANG_Bayan_to_Dasma_Bayan.geojson',
    'Trece_Indang_to_Dasma_Bayan.geojson',
    'IMUS_to_Dasma_Bayan_to_Trece.geojson',
    'SM_Pala_Pala_Terminal_to_GMA.geojson',
    'IMUS_to_Dasma_Bayan_to_Silang.geojson',
    'J_E_F_to_Bayan_via_Summerwind.geojson',
    'Dasma_Bayan_to_Imus_Malagasang.geojson',
    'Robinson_Pala_Pala_to_Paliparan.geojson',
    'DBB_F_to_DBB_1_via_Bautista_Arena.geojson',
    'DBB_1_to_Imus_Bacoor_Zapote_Baclaran.geojson',
    'DBB_C_to_Baclaran_Zapote_Bacoor_Imus.geojson',
    'DBB_F_to_DBB_G_via_Bautista_Kadiwa_Arena.geojson',
    'GMA_to_Imus_Bacoor_via_Aguinaldo_Highway.geojson',
    'DBB_1_to_WalterMart_Terminal_via_Salitran.geojson',
    'SM_Pala_Pala_Terminal_to_DBB_C_9am_to_9pm.geojson',
    'SM_Pala_Pala_Terminal_to_Trece_Tejero_Indang.geojson',
    'Paliparan_to_Molino_Zapote_Baclaran_via_Molino.geojson',
    'Robinson_Pala_Pala_Tawid_to_Trece_Indang_Tejero.geojson',
    'Trece_Indang_to_Zapote_Bacoor_Aguinaldo_Highway.geojson',
    'Dasma_Imus_Bacoor_Baclaran_Zapote_to_Silang_Tagaytay.geojson',
    'SM_Pala_Pala_Terminal_to_DBB_C_before_9am_to_after_9pm.geojson',
    'DBB_1_to_Salitran_north_and_south_bound_different_route.geojson',
    'TRECE_to_Dasma_Bayan_to_Salitran_Imus_Aguinaldo_Highway_and_Imus_Salitran_to_Trece_Aguinaldo_Highway.geojson',
  ];

  Future<void> init() async {
    if (_isInitialized) return;
    _allFeatures.clear();

    for (String fileName in routeFiles) {
      try {
        final String content = await rootBundle.loadString('assets/jeepney_routes/$fileName');
        final Map<String, dynamic> data = json.decode(content);
        final List featuresJson = data['features'] ?? [];
        for (var f in featuresJson) {
          if (f['geometry'] != null && f['geometry']['coordinates'] != null) {
            final feature = JeepneyFeature.fromJson(f);
            if (feature.coordinates.length >= 2) {
              _allFeatures.add(feature);
            }
          }
        }
      } catch (e) {
        // Skip malformed or unreadable geojson silently
      }
    }
    _isInitialized = true;
  }

  /// Calculates jeepney routes from [from] to [to]
  Future<List<CommuteOption>> findJeepneyRoutes(LatLng from, LatLng to) async {
    await init();

    // Move heavy spatial calculations to an isolate using compute to prevent freezing UI/ANR
    return compute(_findJeepneyRoutesIsolate, _RoutingParams(from: from, to: to, features: _allFeatures));
  }

  static List<CommuteOption> _findJeepneyRoutesIsolate(_RoutingParams params) {
    final from = params.from;
    final to = params.to;
    final features = params.features;
    final distanceCalc = const Distance();

    // Determine overall travel direction (where the user is coming FROM and going TO)
    bool isGoingNorthbound = to.latitude > from.latitude;
    String userDirection = isGoingNorthbound ? "Northbound" : "Southbound";

    // 1. First search direct (single jeepney) routes
    List<CommuteOption> directOptions = _findDirectRoutesIsolate(params, distanceCalc);

    // 2. Search multi-modal / transfer routes (2 jeepney legs with a transfer hub / walk)
    List<CommuteOption> transferOptions = _findTransferRoutesIsolate(params, distanceCalc);

    List<CommuteOption> allOptions = [...directOptions, ...transferOptions];

    if (allOptions.isEmpty) {
      return [_generateDirectWalkOptionStatic(from, to, distanceCalc)];
    }

    // Sort options: prioritize transfers count, then fare, then total time
    allOptions.sort((a, b) {
      int transferComp = a.transferCount.compareTo(b.transferCount);
      if (transferComp != 0) return transferComp;
      return a.totalTimeMin.compareTo(b.totalTimeMin);
    });

    // Tag top options clearly Sakay.ph style
    List<CommuteOption> finalOptions = [];
    for (int i = 0; i < allOptions.length && i < 4; i++) {
      var opt = allOptions[i];
      String category = opt.category;
      if (i == 0 && opt.transferCount == 0) category = 'Recommended (Direct)';
      if (i == 0 && opt.transferCount > 0) category = 'Recommended (1 Transfer)';
      if (i == 1) category = 'Cheapest';
      if (i == 2) category = 'Alternative Route';

      finalOptions.add(CommuteOption(
        id: opt.id,
        segments: opt.segments,
        category: category,
        totalFare: opt.totalFare,
        totalTimeMin: opt.totalTimeMin,
        transferCount: opt.transferCount,
      ));
    }

    return finalOptions;
  }

  static List<CommuteOption> _findDirectRoutesIsolate(_RoutingParams params, Distance distanceCalc) {
    final from = params.from;
    final to = params.to;
    final features = params.features;
    bool isGoingNorthbound = to.latitude > from.latitude;
    String userDirection = isGoingNorthbound ? "Northbound" : "Southbound";

    List<_MatchedJeepRoute> candidates = [];

    for (var feature in features) {
      final coords = feature.coordinates;
      _PointProjection bestFrom = _getClosestPointOnPathStatic(from, coords, distanceCalc);
      _PointProjection bestTo = _getClosestPointOnPathStatic(to, coords, distanceCalc);

      if (bestFrom.distanceMeters <= 1200 && bestTo.distanceMeters <= 1200) {
        int startIndex = bestFrom.segmentIndex;
        int endIndex = bestTo.segmentIndex;

        bool isRouteDirectionMatching = true;
        if (feature.bound != null) {
          if (isGoingNorthbound && feature.bound!.toLowerCase().contains("south")) {
            isRouteDirectionMatching = false;
          } else if (!isGoingNorthbound && feature.bound!.toLowerCase().contains("north")) {
            isRouteDirectionMatching = false;
          }
        }

        String displayPlacard = feature.placard;
        if (!displayPlacard.contains("bound") && !displayPlacard.contains("Bound")) {
          displayPlacard = "$displayPlacard ($userDirection)";
        }

        double rideDistanceMeters = 0;
        List<LatLng> ridePath = [];

        if (startIndex <= endIndex) {
          ridePath.add(bestFrom.projectedPoint);
          for (int i = startIndex + 1; i <= endIndex; i++) {
            ridePath.add(coords[i]);
          }
          ridePath.add(bestTo.projectedPoint);
        } else {
          ridePath.add(bestFrom.projectedPoint);
          for (int i = startIndex; i > endIndex; i--) {
            ridePath.add(coords[i]);
          }
          ridePath.add(bestTo.projectedPoint);
        }

        for (int i = 0; i < ridePath.length - 1; i++) {
          rideDistanceMeters += distanceCalc.as(LengthUnit.Meter, ridePath[i], ridePath[i + 1]);
        }

        if (rideDistanceMeters > 100) {
          double totalWalkMeters = bestFrom.distanceMeters + bestTo.distanceMeters;
          double directionPenalty = isRouteDirectionMatching ? 0 : 5000;

          candidates.add(_MatchedJeepRoute(
            feature: feature,
            displayPlacard: displayPlacard,
            boundDirection: userDirection,
            walkToPoint: bestFrom.projectedPoint,
            walkFromPoint: bestTo.projectedPoint,
            walkToDistanceMeters: bestFrom.distanceMeters,
            walkFromDistanceMeters: bestTo.distanceMeters,
            rideDistanceMeters: rideDistanceMeters,
            ridePath: ridePath,
            totalScore: rideDistanceMeters + (totalWalkMeters * 3) + directionPenalty,
          ));
        }
      }
    }

    candidates.sort((a, b) => a.totalScore.compareTo(b.totalScore));

    Map<String, _MatchedJeepRoute> uniqueRoutes = {};
    for (var c in candidates) {
      String key = c.feature.placard;
      if (!uniqueRoutes.containsKey(key)) {
        uniqueRoutes[key] = c;
      }
    }

    List<CommuteOption> options = [];
    for (var match in uniqueRoutes.values.take(3)) {
      options.add(_buildCommuteOptionStatic(from, to, match, 'Direct Jeep'));
    }
    return options;
  }

  static List<CommuteOption> _findTransferRoutesIsolate(_RoutingParams params, Distance distanceCalc) {
    final from = params.from;
    final to = params.to;
    final features = params.features;

    // Major transfer hubs in Dasma (Kadiwa, Pala-Pala, Bayan Plaza, Salitran)
    final List<Map<String, dynamic>> transferHubs = [
      {'name': 'Kadiwa Market Junction', 'point': const LatLng(14.3216, 120.9412)},
      {'name': 'SM Pala-Pala Terminal', 'point': const LatLng(14.3017, 120.9575)},
      {'name': 'Dasmariñas Bayan Plaza', 'point': const LatLng(14.3284, 120.9329)},
      {'name': 'Salitran Crossing', 'point': const LatLng(14.3437, 120.9549)},
      {'name': 'WalterMart Dasma', 'point': const LatLng(14.3188, 120.9585)},
    ];

    List<CommuteOption> options = [];

    for (var hub in transferHubs) {
      LatLng hubPoint = hub['point'] as LatLng;
      String hubName = hub['name'] as String;

      // Leg 1: From origin to Hub
      var leg1Matches = _findBestRouteForLeg(from, hubPoint, features, distanceCalc);
      // Leg 2: From Hub to destination
      var leg2Matches = _findBestRouteForLeg(hubPoint, to, features, distanceCalc);

      if (leg1Matches != null && leg2Matches != null && leg1Matches.feature.routeId != leg2Matches.feature.routeId) {
        // Build 2-leg transfer commute option
        double walk1 = leg1Matches.walkToDistanceMeters / 1000.0;
        double ride1 = leg1Matches.rideDistanceMeters / 1000.0;
        double walkHub = distanceCalc.as(LengthUnit.Meter, leg1Matches.walkFromPoint, leg2Matches.walkToPoint) / 1000.0;
        double ride2 = leg2Matches.rideDistanceMeters / 1000.0;
        double walk2 = leg2Matches.walkFromDistanceMeters / 1000.0;

        double fare1 = 13.0 + (ride1 > 4.0 ? (ride1 - 4.0) * 1.80 : 0);
        double fare2 = 13.0 + (ride2 > 4.0 ? (ride2 - 4.0) * 1.80 : 0);
        double totalFare = double.parse((fare1 + fare2).toStringAsFixed(2));

        double totalWalkKm = walk1 + walkHub + walk2;
        double totalTimeMin = (totalWalkKm * 12.0) + (ride1 * 3.5) + (ride2 * 3.5) + 6.0; // +6 min wait/transfer

        List<RouteSegment> segments = [];

        // Walk to first jeep
        if (walk1 > 0.03) {
          segments.add(RouteSegment(
            mode: TransitMode.walk,
            fromName: 'Origin Location',
            toName: 'Jeepney Stop (${leg1Matches.feature.placard})',
            path: [from, leg1Matches.walkToPoint],
            distanceKm: double.parse(walk1.toStringAsFixed(2)),
            estimatedTimeMin: (walk1 * 12.0).roundToDouble(),
            fare: 0,
          ));
        }

        // Ride Jeep 1
        segments.add(RouteSegment(
          mode: TransitMode.jeepney,
          fromName: 'Board: ${leg1Matches.feature.placard}',
          toName: 'Transfer Hub: $hubName',
          path: leg1Matches.ridePath,
          distanceKm: double.parse(ride1.toStringAsFixed(2)),
          estimatedTimeMin: (ride1 * 3.5).roundToDouble(),
          fare: double.parse(fare1.toStringAsFixed(2)),
        ));

        // Transfer Walk at Hub
        segments.add(RouteSegment(
          mode: TransitMode.walk,
          fromName: 'Transfer Hub: $hubName',
          toName: 'Next Jeep Pick-up (${leg2Matches.feature.placard})',
          path: [leg1Matches.walkFromPoint, leg2Matches.walkToPoint],
          distanceKm: double.parse(walkHub.toStringAsFixed(2)),
          estimatedTimeMin: (walkHub * 12.0 + 3).roundToDouble(),
          fare: 0,
        ));

        // Ride Jeep 2
        segments.add(RouteSegment(
          mode: TransitMode.jeepney,
          fromName: 'Transfer Board: ${leg2Matches.feature.placard}',
          toName: 'Drop-off near destination',
          path: leg2Matches.ridePath,
          distanceKm: double.parse(ride2.toStringAsFixed(2)),
          estimatedTimeMin: (ride2 * 3.5).roundToDouble(),
          fare: double.parse(fare2.toStringAsFixed(2)),
        ));

        // Walk to destination
        if (walk2 > 0.03) {
          segments.add(RouteSegment(
            mode: TransitMode.walk,
            fromName: 'Drop-off Point',
            toName: 'Final Destination',
            path: [leg2Matches.walkFromPoint, to],
            distanceKm: double.parse(walk2.toStringAsFixed(2)),
            estimatedTimeMin: (walk2 * 12.0).roundToDouble(),
            fare: 0,
          ));
        }

        options.add(CommuteOption(
          id: 'TRANSFER_${leg1Matches.feature.routeId}_${leg2Matches.feature.routeId}',
          segments: segments,
          category: 'Jeepney Transfer via $hubName',
          totalFare: totalFare,
          totalTimeMin: totalTimeMin.roundToDouble(),
          transferCount: 1,
        ));
      }
    }

    return options;
  }

  static _MatchedJeepRoute? _findBestRouteForLeg(LatLng start, LatLng end, List<JeepneyFeature> features, Distance distanceCalc) {
    _MatchedJeepRoute? best;
    double bestScore = double.infinity;

    for (var f in features) {
      final coords = f.coordinates;
      var pStart = _getClosestPointOnPathStatic(start, coords, distanceCalc);
      var pEnd = _getClosestPointOnPathStatic(end, coords, distanceCalc);

      if (pStart.distanceMeters <= 1000 && pEnd.distanceMeters <= 1000) {
        int idx1 = pStart.segmentIndex;
        int idx2 = pEnd.segmentIndex;
        double rideDist = 0;
        List<LatLng> path = [];

        if (idx1 <= idx2) {
          path.add(pStart.projectedPoint);
          for (int i = idx1 + 1; i <= idx2; i++) {
            path.add(coords[i]);
          }
          path.add(pEnd.projectedPoint);
        } else {
          path.add(pStart.projectedPoint);
          for (int i = idx1; i > idx2; i--) {
            path.add(coords[i]);
          }
          path.add(pEnd.projectedPoint);
        }

        for (int i = 0; i < path.length - 1; i++) {
          rideDist += distanceCalc.as(LengthUnit.Meter, path[i], path[i + 1]);
        }

        if (rideDist > 100) {
          double score = rideDist + (pStart.distanceMeters + pEnd.distanceMeters) * 2;
          if (score < bestScore) {
            bestScore = score;
            best = _MatchedJeepRoute(
              feature: f,
              displayPlacard: f.placard,
              boundDirection: 'Forward',
              walkToPoint: pStart.projectedPoint,
              walkFromPoint: pEnd.projectedPoint,
              walkToDistanceMeters: pStart.distanceMeters,
              walkFromDistanceMeters: pEnd.distanceMeters,
              rideDistanceMeters: rideDist,
              ridePath: path,
              totalScore: score,
            );
          }
        }
      }
    }
    return best;
  }

  static CommuteOption _buildCommuteOptionStatic(
    LatLng from,
    LatLng to,
    _MatchedJeepRoute match,
    String category,
  ) {
    double walkToKm = match.walkToDistanceMeters / 1000.0;
    double walkFromKm = match.walkFromDistanceMeters / 1000.0;
    double rideKm = match.rideDistanceMeters / 1000.0;

    double jeepFare = 13.0;
    if (rideKm > 4.0) {
      jeepFare += (rideKm - 4.0) * 1.80;
    }
    jeepFare = double.parse(jeepFare.toStringAsFixed(2));

    double walkTimeMin = ((walkToKm + walkFromKm) * 12.0);
    double jeepTimeMin = (rideKm * 3.5);
    double totalTimeMin = (walkTimeMin + jeepTimeMin + 3.0).roundToDouble();

    List<RouteSegment> segments = [];

    if (walkToKm > 0.03) {
      segments.add(RouteSegment(
        mode: TransitMode.walk,
        fromName: 'Origin (${match.boundDirection == "Northbound" ? "Coming from South" : "Coming from North"})',
        toName: 'Jeepney Pick-up (${match.displayPlacard})',
        path: [from, match.walkToPoint],
        distanceKm: double.parse(walkToKm.toStringAsFixed(2)),
        estimatedTimeMin: (walkToKm * 12.0).roundToDouble(),
        fare: 0,
      ));
    }

    segments.add(RouteSegment(
      mode: TransitMode.jeepney,
      fromName: 'Board: ${match.displayPlacard}',
      toName: 'Drop-off: Near Destination',
      path: match.ridePath,
      distanceKm: double.parse(rideKm.toStringAsFixed(2)),
      estimatedTimeMin: jeepTimeMin.roundToDouble(),
      fare: jeepFare,
    ));

    if (walkFromKm > 0.03) {
      segments.add(RouteSegment(
        mode: TransitMode.walk,
        fromName: 'Jeepney Drop-off Point',
        toName: 'Final Destination',
        path: [match.walkFromPoint, to],
        distanceKm: double.parse(walkFromKm.toStringAsFixed(2)),
        estimatedTimeMin: (walkFromKm * 12.0).roundToDouble(),
        fare: 0,
      ));
    }

    return CommuteOption(
      id: match.feature.routeId,
      segments: segments,
      category: category,
      totalFare: jeepFare,
      totalTimeMin: totalTimeMin,
      transferCount: 0,
    );
  }

  static CommuteOption _generateDirectWalkOptionStatic(LatLng from, LatLng to, Distance distanceCalc) {
    double distKm = distanceCalc.as(LengthUnit.Meter, from, to) / 1000.0;
    double timeMin = (distKm * 12.0).roundToDouble();

    return CommuteOption(
      id: 'WALK_ONLY',
      segments: [
        RouteSegment(
          mode: TransitMode.walk,
          fromName: 'Origin',
          toName: 'Destination',
          path: [from, to],
          distanceKm: double.parse(distKm.toStringAsFixed(2)),
          estimatedTimeMin: timeMin,
          fare: 0.0,
        )
      ],
      category: 'Walking Distance',
      totalFare: 0.0,
      totalTimeMin: timeMin,
      transferCount: 0,
    );
  }

  static _PointProjection _getClosestPointOnPathStatic(LatLng target, List<LatLng> path, Distance distanceCalc) {
    double minDistance = double.infinity;
    LatLng closestPoint = path.first;
    int closestSegmentIndex = 0;

    for (int i = 0; i < path.length - 1; i++) {
      LatLng p1 = path[i];
      LatLng p2 = path[i + 1];

      LatLng proj = _projectPointOnSegmentStatic(target, p1, p2);
      double dist = distanceCalc.as(LengthUnit.Meter, target, proj);

      if (dist < minDistance) {
        minDistance = dist;
        closestPoint = proj;
        closestSegmentIndex = i;
      }
    }

    return _PointProjection(
      projectedPoint: closestPoint,
      distanceMeters: minDistance,
      segmentIndex: closestSegmentIndex,
    );
  }

  static LatLng _projectPointOnSegmentStatic(LatLng p, LatLng a, LatLng b) {
    double x = p.longitude;
    double y = p.latitude;
    double x1 = a.longitude;
    double y1 = a.latitude;
    double x2 = b.longitude;
    double y2 = b.latitude;

    double dx = x2 - x1;
    double dy = y2 - y1;

    if (dx == 0 && dy == 0) return a;

    double t = ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy);
    t = t.clamp(0.0, 1.0);

    return LatLng(y1 + t * dy, x1 + t * dx);
  }
}

class _PointProjection {
  final LatLng projectedPoint;
  final double distanceMeters;
  final int segmentIndex;

  _PointProjection({
    required this.projectedPoint,
    required this.distanceMeters,
    required this.segmentIndex,
  });
}

class _MatchedJeepRoute {
  final JeepneyFeature feature;
  final String displayPlacard;
  final String boundDirection;
  final LatLng walkToPoint;
  final LatLng walkFromPoint;
  final double walkToDistanceMeters;
  final double walkFromDistanceMeters;
  final double rideDistanceMeters;
  final List<LatLng> ridePath;
  final double totalScore;

  _MatchedJeepRoute({
    required this.feature,
    required this.displayPlacard,
    required this.boundDirection,
    required this.walkToPoint,
    required this.walkFromPoint,
    required this.walkToDistanceMeters,
    required this.walkFromDistanceMeters,
    required this.rideDistanceMeters,
    required this.ridePath,
    required this.totalScore,
  });
}
