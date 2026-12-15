import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/jeepney_route_model.dart';
import '../models/transit_models.dart';
import '../models/trip_models.dart';
import 'jeepney_fare_calculator.dart';
import 'route_geometry.dart';

class _RoutingParams {
  final LatLng from;
  final LatLng to;
  final List<JeepneyFeature> features;
  final List<_TransferEdge> transferEdges;
  final List<TransitStop> stops;
  final PassengerFareType passengerType;
  final double walkingRadiusMeters;

  const _RoutingParams({
    required this.from,
    required this.to,
    required this.features,
    required this.transferEdges,
    required this.stops,
    required this.passengerType,
    required this.walkingRadiusMeters,
  });
}

class _Projection {
  final LatLng point;
  final double distanceMeters;
  final double position;

  const _Projection(this.point, this.distanceMeters, this.position);
}

class _TransferEdge {
  final int fromRoute;
  final int toRoute;
  final double fromPosition;
  final double toPosition;
  final LatLng fromPoint;
  final LatLng toPoint;
  final double distanceMeters;

  const _TransferEdge({
    required this.fromRoute,
    required this.toRoute,
    required this.fromPosition,
    required this.toPosition,
    required this.fromPoint,
    required this.toPoint,
    required this.distanceMeters,
  });
}

class _IndexedSegment {
  final int id;
  final int routeIndex;
  final int segmentIndex;
  final LatLng start;
  final LatLng end;

  const _IndexedSegment({
    required this.id,
    required this.routeIndex,
    required this.segmentIndex,
    required this.start,
    required this.end,
  });
}

class _Ride {
  final int routeIndex;
  final _Projection start;
  final _Projection end;
  final List<LatLng> path;
  final double distanceMeters;

  const _Ride({
    required this.routeIndex,
    required this.start,
    required this.end,
    required this.path,
    required this.distanceMeters,
  });
}

class JeepneyRoutingService {
  final List<JeepneyFeature> _allFeatures = [];
  final List<TransitStop> _knownStops = [];
  bool _isInitialized = false;
  Future<void>? _initialization;

  static List<_TransferEdge>? _transferEdgeCache;
  static Future<List<_TransferEdge>>? _transferEdgeBuild;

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

  Future<void> init() => _initialization ??= _loadRoutes();

  Future<void> _loadRoutes() async {
    if (_isInitialized) return;
    _allFeatures.clear();

    for (final fileName in routeFiles) {
      try {
        final content = await rootBundle.loadString(
          'assets/jeepney_routes/$fileName',
        );
        final data = json.decode(content) as Map<String, dynamic>;
        final features = data['features'] as List? ?? const [];
        for (final rawFeature in features) {
          if (rawFeature is! Map<String, dynamic>) continue;
          final geometry = rawFeature['geometry'];
          if (geometry is! Map<String, dynamic> ||
              geometry['coordinates'] == null) {
            continue;
          }
          final feature = JeepneyFeature.fromJson(rawFeature);
          if (feature.coordinates.length >= 2) {
            _allFeatures.add(feature);
          }
        }
      } catch (error, stackTrace) {
        debugPrint('Unable to load Jeepney GeoJSON "$fileName": $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    }

    try {
      final content = await rootBundle.loadString(
        'assets/data/dasma_transit_data.json',
      );
      final data = json.decode(content) as Map<String, dynamic>;
      final stops = data['stops'] as List? ?? const [];
      for (final rawStop in stops) {
        if (rawStop is Map<String, dynamic>) {
          _knownStops.add(TransitStop.fromJson(rawStop));
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Unable to load local stop/landmark context: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    _isInitialized = true;
  }

  Future<List<_TransferEdge>> _getTransferEdges() async {
    final cached = _transferEdgeCache;
    if (cached != null) return cached;

    final pending = _transferEdgeBuild ??= compute(
      _buildTransferEdges,
      List<JeepneyFeature>.unmodifiable(_allFeatures),
    );
    try {
      final edges = await pending;
      _transferEdgeCache = edges;
      return edges;
    } finally {
      _transferEdgeBuild = null;
    }
  }

  Future<List<TripOption>> findJeepneyRoutes(
    LatLng from,
    LatLng to, {
    PassengerFareType passengerType = PassengerFareType.regular,
  }) async {
    await init();
    final transferEdges = await _getTransferEdges();

    final params = _RoutingParams(
      from: from,
      to: to,
      features: List<JeepneyFeature>.unmodifiable(_allFeatures),
      transferEdges: transferEdges,
      stops: List<TransitStop>.unmodifiable(_knownStops),
      passengerType: passengerType,
      walkingRadiusMeters: 500,
    );
    var options = await compute(_findRoutes, params);
    if (options.isEmpty) {
      options = await compute(
        _findRoutes,
        _RoutingParams(
          from: from,
          to: to,
          features: params.features,
          transferEdges: transferEdges,
          stops: params.stops,
          passengerType: passengerType,
          walkingRadiusMeters: 800,
        ),
      );
    }
    if (options.isNotEmpty) return options;
    return [_walkingOnly(from, to, passengerType)];
  }

  static List<TripOption> _findRoutes(_RoutingParams params) {
    final features = params.features;
    if (features.isEmpty) return const [];

    final outgoing = <int, List<_TransferEdge>>{};
    for (final edge in params.transferEdges) {
      outgoing.putIfAbsent(edge.fromRoute, () => []).add(edge);
    }

    final starts = <int, List<_Projection>>{};
    final ends = <int, List<_Projection>>{};
    for (var i = 0; i < features.length; i++) {
      starts[i] = _projectAll(
        params.from,
        features[i].coordinates,
        params.walkingRadiusMeters,
      );
      ends[i] = _projectAll(
        params.to,
        features[i].coordinates,
        params.walkingRadiusMeters,
      );
    }

    final finalRoutes = <int>{
      for (final entry in ends.entries)
        if (entry.value.isNotEmpty) entry.key,
    };
    final routesThatCanReachFinal = <int>{...finalRoutes};
    for (final edge in params.transferEdges) {
      if (finalRoutes.contains(edge.toRoute)) {
        routesThatCanReachFinal.add(edge.fromRoute);
      }
    }

    final found = <String, TripOption>{};
    for (var routeIndex = 0; routeIndex < features.length; routeIndex++) {
      for (final start in starts[routeIndex]!) {
        _searchFrom(
          params: params,
          currentRoute: routeIndex,
          currentStart: start,
          startWalkMeters: start.distanceMeters,
          usedRoutes: {routeIndex},
          rides: const [],
          transferWalks: const [],
          outgoing: outgoing,
          ends: ends,
          finalRoutes: finalRoutes,
          routesThatCanReachFinal: routesThatCanReachFinal,
          found: found,
        );
      }
    }

    final ranked = found.values.toList()..sort(_compareOptions);

    return ranked.take(3).toList();
  }

  static void _searchFrom({
    required _RoutingParams params,
    required int currentRoute,
    required _Projection currentStart,
    required double startWalkMeters,
    required Set<int> usedRoutes,
    required List<_Ride> rides,
    required List<_TransferEdge> transferWalks,
    required Map<int, List<_TransferEdge>> outgoing,
    required Map<int, List<_Projection>> ends,
    required Set<int> finalRoutes,
    required Set<int> routesThatCanReachFinal,
    required Map<String, TripOption> found,
  }) {
    final feature = params.features[currentRoute];
    for (final end in ends[currentRoute]!) {
      if (end.position <= currentStart.position) continue;
      final ride = _createRide(
        currentRoute,
        currentStart,
        end,
        feature.coordinates,
      );
      if (ride == null || ride.distanceMeters < 100) continue;
      _saveOption(
        params: params,
        rides: [...rides, ride],
        transferWalks: transferWalks,
        initialWalkMeters: rides.isEmpty ? startWalkMeters : 0,
        finalWalkMeters: end.distanceMeters,
        found: found,
      );
    }

    if (rides.length >= 2) return;
    for (final edge in outgoing[currentRoute] ?? const <_TransferEdge>[]) {
      if (edge.fromPosition <= currentStart.position ||
          usedRoutes.contains(edge.toRoute) ||
          !(rides.isEmpty ? routesThatCanReachFinal : finalRoutes).contains(
            edge.toRoute,
          )) {
        continue;
      }
      final ride = _createRide(
        currentRoute,
        currentStart,
        _Projection(edge.fromPoint, 0, edge.fromPosition),
        feature.coordinates,
      );
      if (ride == null || ride.distanceMeters < 100) continue;

      _searchFrom(
        params: params,
        currentRoute: edge.toRoute,
        currentStart: _Projection(edge.toPoint, 0, edge.toPosition),
        startWalkMeters: 0,
        usedRoutes: {...usedRoutes, edge.toRoute},
        rides: [...rides, ride],
        transferWalks: [...transferWalks, edge],
        outgoing: outgoing,
        ends: ends,
        finalRoutes: finalRoutes,
        routesThatCanReachFinal: routesThatCanReachFinal,
        found: found,
      );
    }
  }

  static void _saveOption({
    required _RoutingParams params,
    required List<_Ride> rides,
    required List<_TransferEdge> transferWalks,
    required double initialWalkMeters,
    required double finalWalkMeters,
    required Map<String, TripOption> found,
  }) {
    final fares = <int>[];
    var regularFare = 0;
    var discountedFare = 0;
    var rideTime = 0;
    var totalWalkMeters = initialWalkMeters + finalWalkMeters;
    for (final ride in rides) {
      final feature = params.features[ride.routeIndex];
      final distanceKm = ride.distanceMeters / 1000;
      final regular = JeepneyFareCalculator.calculateFare(
        distanceKm,
        isModern: feature.isModern,
      );
      final discounted = JeepneyFareCalculator.calculateFare(
        distanceKm,
        passengerType: PassengerFareType.student,
        isModern: feature.isModern,
      );
      fares.add(
        JeepneyFareCalculator.calculateFare(
          distanceKm,
          passengerType: params.passengerType,
          isModern: feature.isModern,
        ),
      );
      regularFare += regular;
      discountedFare += discounted;
      rideTime += (distanceKm / 15 * 60).round();
    }
    for (final transfer in transferWalks) {
      totalWalkMeters += transfer.distanceMeters;
    }

    final transfersCount = rides.length - 1;
    final transferPenalty = transfersCount * 6;
    final totalTime =
        (totalWalkMeters / 75).round() + rideTime + transferPenalty;
    final totalFare = fares.fold<int>(0, (sum, fare) => sum + fare);
    final routeIds = rides
        .map((ride) => params.features[ride.routeIndex].routeId)
        .join('_');
    final id = '${routeIds}_${rides.length}legs';
    final previous = found[id];
    if (previous != null &&
        _compareScore(
              totalTime,
              transfersCount,
              totalFare,
              previous.totalTimeMin,
              previous.transferCount,
              previous.totalFare,
            ) >=
            0) {
      return;
    }
    if (previous == null && found.length >= 3) {
      final worst = found.values.reduce(
        (a, b) => _compareOptions(a, b) > 0 ? a : b,
      );
      if (_compareScore(
            totalTime,
            transfersCount,
            totalFare,
            worst.totalTimeMin,
            worst.transferCount,
            worst.totalFare,
          ) >=
          0) {
        return;
      }
    }

    final legs = <TripLeg>[];

    if (initialWalkMeters > 5) {
      legs.add(
        _walkLeg(
          params.from,
          rides.first.start.point,
          initialWalkMeters,
          'Origin',
          '${params.features[rides.first.routeIndex].placard} boarding point',
        ),
      );
    }

    for (var i = 0; i < rides.length; i++) {
      final ride = rides[i];
      final feature = params.features[ride.routeIndex];
      final distanceKm = ride.distanceMeters / 1000;
      final duration = (distanceKm / 15 * 60).round();
      final fare = fares[i];
      final landmark = _nearestStopName(ride.end.point, params.stops);
      final landmarkSuffix = landmark == null ? '' : ' near $landmark';

      final isTransferAlight = i < transferWalks.length;
      final boardingName = i == 0
          ? 'Boarding point near origin'
          : 'Transfer boarding point';
      final alightingName = isTransferAlight
          ? 'Transfer point'
          : 'Alighting point near destination';
      legs.add(
        TripLeg(
          mode: TransitMode.jeepney,
          fromName: boardingName,
          toName: alightingName,
          instruction:
              'Ride ${feature.placard} from $boardingName to $alightingName',
          path: ride.path,
          distanceKm: distanceKm,
          estimatedTimeMin: duration,
          fare: fare,
          routeId: feature.routeId,
          placard: feature.placard,
          bound: feature.bound,
          origin: feature.origin,
          destination: feature.destination,
          via: feature.via,
          isModern: feature.isModern,
          routePath: feature.coordinates,
          boardingCoordIndex: ride.start.position.floor(),
          alightingCoordIndex: ride.end.position.floor(),
          boardingPosition: ride.start.position,
          alightingPosition: ride.end.position,
          paraPoint: ride.end.point,
          distanceFromRouteMeters: isTransferAlight
              ? transferWalks[i].distanceMeters
              : finalWalkMeters,
          paraLandmark: landmark,
          paraLabel: isTransferAlight
              ? 'Alight here to transfer$landmarkSuffix'
              : 'Para here$landmarkSuffix (~${finalWalkMeters.round()}m walk to destination)',
        ),
      );

      if (isTransferAlight) {
        final transfer = transferWalks[i];
        if (transfer.distanceMeters > 5) {
          legs.add(
            _walkLeg(
              transfer.fromPoint,
              transfer.toPoint,
              transfer.distanceMeters,
              alightingName,
              '${params.features[transfer.toRoute].placard} boarding point',
            ),
          );
        }
      }
    }

    if (finalWalkMeters > 5) {
      legs.add(
        _walkLeg(
          rides.last.end.point,
          params.to,
          finalWalkMeters,
          'Alighting point near destination',
          'Destination',
        ),
      );
    }

    found[id] = TripOption(
      id: id,
      legs: legs,
      category: transfersCount == 0 ? 'Direct Jeepney' : 'Jeepney Transfer',
      fareBreakdown: FareBreakdown(
        totalFare: totalFare,
        regularTotalFare: regularFare,
        discountedTotalFare: discountedFare,
        passengerType: params.passengerType,
        jeepneyLegFares: List.unmodifiable(fares),
      ),
      totalTimeMin: totalTime,
      transferCount: transfersCount,
    );
    if (found.length > 3) {
      final worst = found.values.reduce(
        (a, b) => _compareOptions(a, b) > 0 ? a : b,
      );
      found.remove(worst.id);
    }
  }

  static int _compareOptions(TripOption a, TripOption b) {
    return _compareScore(
      a.totalTimeMin,
      a.transferCount,
      a.totalFare,
      b.totalTimeMin,
      b.transferCount,
      b.totalFare,
    );
  }

  static int _compareScore(
    int timeA,
    int transfersA,
    int fareA,
    int timeB,
    int transfersB,
    int fareB,
  ) {
    final timeComparison = timeA.compareTo(timeB);
    if (timeComparison != 0) return timeComparison;
    final transferComparison = transfersA.compareTo(transfersB);
    if (transferComparison != 0) return transferComparison;
    return fareA.compareTo(fareB);
  }

  static TripLeg _walkLeg(
    LatLng from,
    LatLng to,
    double distanceMeters,
    String fromName,
    String toName,
  ) {
    final roundedMeters = distanceMeters.round();
    final minutes = (distanceMeters / 75).round();
    return TripLeg(
      mode: TransitMode.walk,
      fromName: fromName,
      toName: toName,
      instruction: 'Walk ${roundedMeters}m ($minutes min) to $toName',
      path: [from, to],
      distanceKm: distanceMeters / 1000,
      estimatedTimeMin: minutes,
      fare: 0,
    );
  }

  static String? _nearestStopName(LatLng point, List<TransitStop> stops) {
    TransitStop? nearest;
    var closestMeters = 250.0;
    for (final stop in stops) {
      final meters = const Distance().as(
        LengthUnit.Meter,
        point,
        stop.location,
      );
      if (meters < closestMeters) {
        closestMeters = meters;
        nearest = stop;
      }
    }
    return nearest?.name;
  }

  static TripOption _walkingOnly(
    LatLng from,
    LatLng to,
    PassengerFareType passengerType,
  ) {
    final meters = const Distance().as(LengthUnit.Meter, from, to);
    final time = (meters / 75).round();
    return TripOption(
      id: 'WALK_ONLY',
      legs: [_walkLeg(from, to, meters, 'Origin', 'Destination')],
      category: 'Walking only',
      fareBreakdown: FareBreakdown(
        totalFare: 0,
        regularTotalFare: 0,
        discountedTotalFare: 0,
        passengerType: passengerType,
        jeepneyLegFares: const [],
      ),
      totalTimeMin: time,
      transferCount: 0,
    );
  }

  static _Ride? _createRide(
    int routeIndex,
    _Projection start,
    _Projection end,
    List<LatLng> coordinates,
  ) {
    if (end.position <= start.position) return null;
    final path = RouteGeometry.slice(coordinates, start.position, end.position);
    final distanceMeters = RouteGeometry.measure(path);
    if (distanceMeters <= 0) return null;
    return _Ride(
      routeIndex: routeIndex,
      start: start,
      end: end,
      path: path,
      distanceMeters: distanceMeters,
    );
  }

  static List<_Projection> _projectAll(
    LatLng target,
    List<LatLng> path,
    double maxDistanceMeters,
  ) {
    final projections = <_Projection>[];
    for (var i = 0; i < path.length - 1; i++) {
      final projected = _projectOnSegment(target, path[i], path[i + 1]);
      final distance = const Distance().as(
        LengthUnit.Meter,
        target,
        projected.point,
      );
      if (distance <= maxDistanceMeters) {
        projections.add(
          _Projection(projected.point, distance, i + projected.fraction),
        );
      }
    }

    projections.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    final unique = <_Projection>[];
    for (final projection in projections) {
      final isDuplicate = unique.any(
        (existing) =>
            (existing.position - projection.position).abs() < 0.5 &&
            const Distance().as(
                  LengthUnit.Meter,
                  existing.point,
                  projection.point,
                ) <
                8,
      );
      if (!isDuplicate) unique.add(projection);
    }
    return unique;
  }

  static List<_TransferEdge> _buildTransferEdges(
    List<JeepneyFeature> features,
  ) {
    const latitudeCellSize = 0.0023;
    const longitudeCellSize = 0.0025;
    int latitudeCell(double latitude) => (latitude / latitudeCellSize).floor();
    int longitudeCell(double longitude) =>
        (longitude / longitudeCellSize).floor();
    int cellKey(int latitude, int longitude) => latitude * 100000 + longitude;

    final segmentGrid = <int, List<_IndexedSegment>>{};
    var segmentId = 0;
    for (var routeIndex = 0; routeIndex < features.length; routeIndex++) {
      final path = features[routeIndex].coordinates;
      for (var i = 0; i < path.length - 1; i++) {
        final segment = _IndexedSegment(
          id: segmentId++,
          routeIndex: routeIndex,
          segmentIndex: i,
          start: path[i],
          end: path[i + 1],
        );
        final minLat = latitudeCell(
          segment.start.latitude < segment.end.latitude
              ? segment.start.latitude
              : segment.end.latitude,
        );
        final maxLat = latitudeCell(
          segment.start.latitude > segment.end.latitude
              ? segment.start.latitude
              : segment.end.latitude,
        );
        final minLng = longitudeCell(
          segment.start.longitude < segment.end.longitude
              ? segment.start.longitude
              : segment.end.longitude,
        );
        final maxLng = longitudeCell(
          segment.start.longitude > segment.end.longitude
              ? segment.start.longitude
              : segment.end.longitude,
        );
        for (var lat = minLat; lat <= maxLat; lat++) {
          for (var lng = minLng; lng <= maxLng; lng++) {
            segmentGrid.putIfAbsent(cellKey(lat, lng), () => []).add(segment);
          }
        }
      }
    }

    final edgesByBucket = <String, _TransferEdge>{};
    for (var fromRoute = 0; fromRoute < features.length; fromRoute++) {
      final fromPath = features[fromRoute].coordinates;
      for (var vertex = 0; vertex < fromPath.length; vertex++) {
        final point = fromPath[vertex];
        final centerLat = latitudeCell(point.latitude);
        final centerLng = longitudeCell(point.longitude);
        final visitedSegments = <int>{};
        final nearestByRoute = <int, _TransferEdge>{};
        for (var latOffset = -2; latOffset <= 2; latOffset++) {
          for (var lngOffset = -2; lngOffset <= 2; lngOffset++) {
            final nearby =
                segmentGrid[cellKey(
                  centerLat + latOffset,
                  centerLng + lngOffset,
                )];
            if (nearby == null) continue;
            for (final segment in nearby) {
              if (segment.routeIndex == fromRoute ||
                  features[segment.routeIndex].routeId ==
                      features[fromRoute].routeId ||
                  !visitedSegments.add(segment.id)) {
                continue;
              }
              final projection = _projectOnSegment(
                point,
                segment.start,
                segment.end,
              );
              final distance = const Distance().as(
                LengthUnit.Meter,
                point,
                projection.point,
              );
              if (distance > 250) continue;
              final edge = _TransferEdge(
                fromRoute: fromRoute,
                toRoute: segment.routeIndex,
                fromPosition: vertex.toDouble(),
                toPosition: segment.segmentIndex + projection.fraction,
                fromPoint: point,
                toPoint: projection.point,
                distanceMeters: distance,
              );
              final existing = nearestByRoute[segment.routeIndex];
              if (existing == null || distance < existing.distanceMeters) {
                nearestByRoute[segment.routeIndex] = edge;
              }
            }
          }
        }
        for (final edge in nearestByRoute.values) {
          final key =
              '${edge.fromRoute}:${edge.toRoute}:${(edge.fromPosition / 3).floor()}:${(edge.toPosition / 3).floor()}';
          final existing = edgesByBucket[key];
          if (existing == null ||
              edge.distanceMeters < existing.distanceMeters) {
            edgesByBucket[key] = edge;
          }
        }
      }
    }

    final byRoutePair = <String, List<_TransferEdge>>{};
    for (final edge in edgesByBucket.values) {
      byRoutePair
          .putIfAbsent('${edge.fromRoute}:${edge.toRoute}', () => [])
          .add(edge);
    }

    final edges = <_TransferEdge>[];
    for (final candidates in byRoutePair.values) {
      candidates.sort((a, b) => a.fromPosition.compareTo(b.fromPosition));
      const maxTransferNodesPerRoutePair = 16;
      if (candidates.length <= maxTransferNodesPerRoutePair) {
        edges.addAll(candidates);
      } else {
        for (var i = 0; i < maxTransferNodesPerRoutePair; i++) {
          final index =
              (i * (candidates.length - 1) / (maxTransferNodesPerRoutePair - 1))
                  .round();
          edges.add(candidates[index]);
        }
      }
    }
    return edges;
  }

  static ({LatLng point, double fraction}) _projectOnSegment(
    LatLng target,
    LatLng start,
    LatLng end,
  ) {
    final projection = RouteGeometry.closestPointOnSegment(target, start, end);
    return (point: projection.point, fraction: projection.segmentFraction);
  }
}
