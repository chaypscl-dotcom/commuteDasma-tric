import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/jeepney_route_model.dart';
import '../models/transit_models.dart';
import '../models/trip_models.dart';
import 'jeepney_fare_calculator.dart';
import 'route_geometry.dart';
import 'walking_route_service.dart';

class _RoutingParams {
  final LatLng from;
  final LatLng to;
  final List<JeepneyFeature> features;
  final List<_TransferEdge> transferEdges;
  final List<TransitStop> stops;
  final PassengerFareType passengerType;
  final double originWalkingRadiusMeters;
  final double destinationWalkingRadiusMeters;
  final int maxTransfers;

  const _RoutingParams({
    required this.from,
    required this.to,
    required this.features,
    required this.transferEdges,
    required this.stops,
    required this.passengerType,
    required this.originWalkingRadiusMeters,
    required this.destinationWalkingRadiusMeters,
    required this.maxTransfers,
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
  final WalkingRouteService _walkingRouteService;
  final List<JeepneyFeature> _allFeatures = [];
  final List<TransitStop> _knownStops = [];
  bool _isInitialized = false;
  Future<void>? _initialization;

  static List<_TransferEdge>? _transferEdgeCache;
  static Future<List<_TransferEdge>>? _transferEdgeBuild;

  JeepneyRoutingService({WalkingRouteService? walkingRouteService})
    : _walkingRouteService = walkingRouteService ?? WalkingRouteService.shared;

  bool get isInitialized => _isInitialized;

  void _debugNearestSnaps(LatLng origin, LatLng destination) {
    if (_allFeatures.isEmpty) return;
    const distance = Distance();
    final originRows = <({String label, double meters})>[];
    final destinationRows = <({String label, double meters})>[];

    for (final feature in _allFeatures) {
      final originProjection = _nearestProjection(origin, feature.coordinates);
      final destinationProjection = _nearestProjection(
        destination,
        feature.coordinates,
      );
      if (originProjection != null) {
        originRows.add((
          label:
              '${feature.routeId}/${feature.direction}: '
              '${originProjection.distanceMeters.round()}m '
              'at index=${originProjection.position.toStringAsFixed(3)} '
              'point=${originProjection.point.latitude.toStringAsFixed(5)},'
              '${originProjection.point.longitude.toStringAsFixed(5)}',
          meters: originProjection.distanceMeters,
        ));
      }
      if (destinationProjection != null) {
        destinationRows.add((
          label:
              '${feature.routeId}/${feature.direction}: '
              '${destinationProjection.distanceMeters.round()}m '
              'at index=${destinationProjection.position.toStringAsFixed(3)} '
              'point=${destinationProjection.point.latitude.toStringAsFixed(5)},'
              '${destinationProjection.point.longitude.toStringAsFixed(5)}',
          meters: destinationProjection.distanceMeters,
        ));
      }
    }

    originRows.sort((a, b) => a.meters.compareTo(b.meters));
    destinationRows.sort((a, b) => a.meters.compareTo(b.meters));
    debugPrint('[JeepneyRoutingService] Segment snaps for query:');
    for (final row in originRows.take(8)) {
      debugPrint('[JeepneyRoutingService] origin -> ${row.label}');
    }
    for (final row in destinationRows.take(8)) {
      debugPrint('[JeepneyRoutingService] destination -> ${row.label}');
    }

    for (final feature in _allFeatures) {
      final start = _nearestProjection(origin, feature.coordinates);
      final end = _nearestProjection(destination, feature.coordinates);
      if (start == null || end == null) continue;
      final originFirstVertex = distance.as(
        LengthUnit.Meter,
        origin,
        feature.coordinates.first,
      );
      debugPrint(
        '[JeepneyRoutingService] Candidate ${feature.routeId}/'
        '${feature.direction}: originSegment=${start.distanceMeters.round()}m '
        'originFirstVertex=${originFirstVertex.round()}m '
        'boardingIndex=${start.position.toStringAsFixed(3)} '
        'alightingIndex=${end.position.toStringAsFixed(3)} '
        'forward=${start.position < end.position}',
      );
    }
  }

  static _Projection? _nearestProjection(LatLng target, List<LatLng> path) {
    if (path.length < 2) return null;
    _Projection? nearest;
    for (var i = 0; i < path.length - 1; i++) {
      final projection = _projectOnSegment(target, path[i], path[i + 1]);
      final point = projection.point;
      final meters = const Distance().as(LengthUnit.Meter, target, point);
      final candidate = _Projection(point, meters, i + projection.fraction);
      if (nearest == null ||
          candidate.distanceMeters < nearest.distanceMeters) {
        nearest = candidate;
      }
    }
    return nearest;
  }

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
    debugPrint(
      '[JeepneyRoutingService] Loaded ${_allFeatures.length} directional '
      'GeoJSON features:',
    );
    for (final feature in _allFeatures) {
      debugPrint(
        '[JeepneyRoutingService] route_id=${feature.routeId} '
        'direction=${feature.direction ?? "unknown"} '
        'coordinates=${feature.coordinates.length}',
      );
    }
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
    debugPrint(
      '[JeepneyRoutingService] Query origin=${from.latitude},${from.longitude} '
      'destination=${to.latitude},${to.longitude}',
    );
    _debugNearestSnaps(from, to);
    final transferEdges = await _getTransferEdges();
    final features = List<JeepneyFeature>.unmodifiable(_allFeatures);
    final stops = List<TransitStop>.unmodifiable(_knownStops);
    _RoutingParams paramsAt(double radius) => _RoutingParams(
      from: from,
      to: to,
      features: features,
      transferEdges: transferEdges,
      stops: stops,
      passengerType: passengerType,
      originWalkingRadiusMeters: radius,
      destinationWalkingRadiusMeters: radius,
      maxTransfers: 1,
    );

    var candidates = await compute(_findRoutes, paramsAt(500));
    debugPrint(
      '[JeepneyRoutingService] Stage 500m candidates=${candidates.length}',
    );
    if (candidates.length < 2) {
      candidates = [
        ...candidates,
        ...await compute(_findRoutes, paramsAt(1000)),
      ];
      debugPrint(
        '[JeepneyRoutingService] Stage 1000m candidates=${candidates.length}',
      );
    }
    if (candidates.isEmpty) {
      candidates = await compute(_findRoutes, paramsAt(2500));
      debugPrint(
        '[JeepneyRoutingService] Stage 2500m candidates=${candidates.length}',
      );
    }
    if (candidates.isEmpty) {
      candidates = await compute(
        _findRoutes,
        _RoutingParams(
          from: from,
          to: to,
          features: features,
          transferEdges: transferEdges,
          stops: stops,
          passengerType: passengerType,
          originWalkingRadiusMeters: 2500,
          destinationWalkingRadiusMeters: 2500,
          maxTransfers: 2,
        ),
      );
    }

    final walkingOnly = await _resolveWalkingPaths(
      _walkingOnly(from, to, passengerType),
    );
    if (walkingOnly.totalWalkingMeters > 1000 && candidates.isEmpty) {
      return const [];
    }
    if (candidates.isEmpty) {
      return [walkingOnly];
    }

    final shortlist = candidates.toList()..sort(_compareOptions);
    final streetResolved = await Future.wait(
      shortlist.take(12).map(_resolveWalkingPaths),
    );
    final reachable = streetResolved.where(_hasAcceptableTransferWalk).toList();
    if (reachable.isEmpty) {
      final walkingOnly = await _resolveWalkingPaths(
        _walkingOnly(from, to, passengerType),
      );
      return walkingOnly.totalWalkingMeters <= 1000 ? [walkingOnly] : const [];
    }

    final options = _deduplicateOptions(reachable)..sort(_compareOptions);
    return options.take(3).toList();
  }

  static bool _hasAcceptableTransferWalk(TripOption option) {
    return option.legs
        .where(
          (leg) =>
              leg.mode == TransitMode.walk && leg.fromName == 'Transfer point',
        )
        .every((leg) => leg.distanceKm * 1000 <= 350);
  }

  Future<TripOption> _resolveWalkingPaths(TripOption option) async {
    final walkingIndices = <int>[];
    final requests = <Future<WalkingRouteResult>>[];
    for (var i = 0; i < option.legs.length; i++) {
      final leg = option.legs[i];
      if (leg.mode != TransitMode.walk || leg.path.length < 2) continue;
      walkingIndices.add(i);
      requests.add(_walkingRouteService.route(leg.path.first, leg.path.last));
    }
    if (requests.isEmpty) return option;

    final results = await Future.wait(requests);
    final legs = [...option.legs];
    for (var i = 0; i < walkingIndices.length; i++) {
      final legIndex = walkingIndices[i];
      final leg = legs[legIndex];
      final result = results[i];
      final distanceMeters = result.distanceMeters;
      final durationMinutes = (result.durationSeconds / 60).round();
      debugPrint(
        '[JeepneyRoutingService] Walk ${leg.fromName} -> ${leg.toName}: '
        'streetDistance=${distanceMeters.round()}m '
        'streetDuration=$durationMinutes min '
        'estimated=${result.isEstimatedStreetPath}',
      );
      final pathDescription = result.isEstimatedStreetPath
          ? 'via approximate streets'
          : 'via streets';
      legs[legIndex] = leg.copyWith(
        path: result.points,
        distanceKm: distanceMeters / 1000,
        estimatedTimeMin: durationMinutes,
        instruction:
            'Walk ${distanceMeters.round()} m ($durationMinutes min) '
            '$pathDescription to ${leg.toName}',
        isEstimatedStreetPath: result.isEstimatedStreetPath,
      );

      final previousRideIndex = legs
          .take(legIndex)
          .toList()
          .lastIndexWhere((item) => item.mode == TransitMode.jeepney);
      if (previousRideIndex >= 0 &&
          (leg.fromName == 'Transfer point' || leg.toName == 'Destination')) {
        final ride = legs[previousRideIndex];
        final isFinalWalk = leg.toName == 'Destination';
        final landmarkSuffix = ride.paraLandmark == null
            ? ''
            : ' near ${ride.paraLandmark}';
        final finalWalkLabel = distanceMeters > 800
            ? 'Alight at closest highway stop '
                  '(~${(distanceMeters / 1000).toStringAsFixed(1)} km to '
                  'destination — walk or take a local tricycle)'
            : 'Para here$landmarkSuffix '
                  '(~${distanceMeters.round()}m walk to destination)';
        legs[previousRideIndex] = ride.copyWith(
          distanceFromRouteMeters: distanceMeters,
          paraLabel: isFinalWalk ? finalWalkLabel : ride.paraLabel,
        );
        if (distanceMeters > 800 && isFinalWalk) {
          legs[legIndex] = legs[legIndex].copyWith(
            instruction:
                'Walk ${(distanceMeters.round())} m '
                '($durationMinutes min) via approximate streets '
                'to destination; a local tricycle may be available',
          );
        }
      }
    }

    final totalTime =
        legs.fold<int>(0, (total, leg) => total + leg.estimatedTimeMin) +
        option.transferCount * 6;
    return option.copyWith(legs: legs, totalTimeMin: totalTime);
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
        params.originWalkingRadiusMeters,
      );
      ends[i] = _projectAll(
        params.to,
        features[i].coordinates,
        params.destinationWalkingRadiusMeters,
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

    return ranked.take(30).toList();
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
      if (rides.isNotEmpty && ride.distanceMeters < 400) continue;
      if (rides.isNotEmpty &&
          const Distance().as(LengthUnit.Meter, end.point, params.to) >
              const Distance().as(
                    LengthUnit.Meter,
                    currentStart.point,
                    params.to,
                  ) +
                  350 &&
          end.distanceMeters > 250) {
        continue;
      }
      _saveOption(
        params: params,
        rides: [...rides, ride],
        transferWalks: transferWalks,
        initialWalkMeters: rides.isEmpty ? startWalkMeters : 0,
        finalWalkMeters: end.distanceMeters,
        found: found,
      );
    }

    if (rides.length >= params.maxTransfers) return;
    for (final edge in outgoing[currentRoute] ?? const <_TransferEdge>[]) {
      if (edge.fromPosition <= currentStart.position ||
          usedRoutes.contains(edge.toRoute) ||
          !(rides.isEmpty ? routesThatCanReachFinal : finalRoutes).contains(
            edge.toRoute,
          )) {
        continue;
      }
      final routeContinuesToDestination = ends[currentRoute]!.any((end) {
        if (end.position <= edge.fromPosition) return false;
        final continuation = _createRide(
          currentRoute,
          _Projection(edge.fromPoint, 0, edge.fromPosition),
          end,
          feature.coordinates,
        );
        return continuation != null && continuation.distanceMeters >= 400;
      });
      if (routeContinuesToDestination) continue;

      final ride = _createRide(
        currentRoute,
        currentStart,
        _Projection(edge.fromPoint, 0, edge.fromPosition),
        feature.coordinates,
      );
      if (ride == null || ride.distanceMeters < 400) continue;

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
    var totalWalkMeters =
        (initialWalkMeters + finalWalkMeters) *
        WalkingRouteService.offlineDetourFactor;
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
      totalWalkMeters +=
          transfer.distanceMeters * WalkingRouteService.offlineDetourFactor;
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
    final effortScore =
        rideTime +
        totalWalkMeters / 75 * 1.8 +
        transfersCount * 12.0 +
        (transfersCount > 1 ? (transfersCount - 1) * 8.0 : 0) +
        totalFare * 0.15;
    if (previous != null &&
        _compareMetrics(
              effortScore,
              totalWalkMeters,
              transfersCount,
              totalFare,
              totalTime,
              previous.effortScore,
              previous.totalWalkingMeters,
              previous.transferCount,
              previous.totalFare,
              previous.totalTimeMin,
            ) >=
            0) {
      return;
    }
    if (previous == null && found.length >= 30) {
      final worst = found.values.reduce(
        (a, b) => _compareOptions(a, b) > 0 ? a : b,
      );
      if (_compareMetrics(
            effortScore,
            totalWalkMeters,
            transfersCount,
            totalFare,
            totalTime,
            worst.effortScore,
            worst.totalWalkingMeters,
            worst.transferCount,
            worst.totalFare,
            worst.totalTimeMin,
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
    if (found.length > 30) {
      final worst = found.values.reduce(
        (a, b) => _compareOptions(a, b) > 0 ? a : b,
      );
      found.remove(worst.id);
    }
  }

  static int _compareOptions(TripOption a, TripOption b) {
    return _compareMetrics(
      a.effortScore,
      a.totalWalkingMeters,
      a.transferCount,
      a.totalFare,
      a.totalTimeMin,
      b.effortScore,
      b.totalWalkingMeters,
      b.transferCount,
      b.totalFare,
      b.totalTimeMin,
    );
  }

  static List<TripOption> _deduplicateOptions(List<TripOption> candidates) {
    final ordered = candidates.toList()
      ..sort((a, b) {
        final walkingComparison = a.totalWalkingMeters.compareTo(
          b.totalWalkingMeters,
        );
        return walkingComparison != 0
            ? walkingComparison
            : _compareOptions(a, b);
      });
    final grouped = <TripOption>[];

    for (final candidate in ordered) {
      final matchIndex = grouped.indexWhere(
        (primary) => _sameCommuteSignature(primary, candidate),
      );
      if (matchIndex < 0) {
        grouped.add(candidate);
        continue;
      }

      final primary = grouped[matchIndex];
      final useCandidate =
          candidate.totalWalkingMeters < primary.totalWalkingMeters;
      final chosen = useCandidate ? candidate : primary;
      final other = useCandidate ? primary : candidate;
      final primaryPlacards = chosen.legs
          .where((leg) => leg.mode == TransitMode.jeepney)
          .map((leg) => leg.placard)
          .whereType<String>()
          .toSet();
      final alternatives = <String>{
        ...chosen.alternativePlacards,
        ...other.alternativePlacards,
        ...other.legs
            .where((leg) => leg.mode == TransitMode.jeepney)
            .map((leg) => leg.placard)
            .whereType<String>(),
      }..removeAll(primaryPlacards);
      grouped[matchIndex] = chosen.copyWith(
        alternativePlacards: alternatives.toList()..sort(),
      );
    }

    return grouped;
  }

  static bool _sameCommuteSignature(TripOption first, TripOption second) {
    if (first.transferCount != second.transferCount) return false;
    final firstRides = first.legs
        .where((leg) => leg.mode == TransitMode.jeepney)
        .toList();
    final secondRides = second.legs
        .where((leg) => leg.mode == TransitMode.jeepney)
        .toList();
    if (firstRides.length != secondRides.length || firstRides.isEmpty) {
      return false;
    }
    if (const Distance().as(
          LengthUnit.Meter,
          firstRides.first.path.first,
          secondRides.first.path.first,
        ) >
        150) {
      return false;
    }
    if (const Distance().as(
          LengthUnit.Meter,
          firstRides.last.path.last,
          secondRides.last.path.last,
        ) >
        150) {
      return false;
    }

    for (var i = 0; i < firstRides.length; i++) {
      if (!_pathsShareCorridor(firstRides[i].path, secondRides[i].path)) {
        return false;
      }
    }
    return true;
  }

  static bool _pathsShareCorridor(List<LatLng> first, List<LatLng> second) {
    if (first.length < 2 || second.length < 2) return false;
    final firstMeters = RouteGeometry.measure(first);
    final secondMeters = RouteGeometry.measure(second);
    final shorter = firstMeters <= secondMeters ? first : second;
    final longer = firstMeters <= secondMeters ? second : first;
    final shorterMeters = math.min(firstMeters, secondMeters);
    final longerMeters = math.max(firstMeters, secondMeters);
    if (shorterMeters == 0 || shorterMeters / longerMeters < 0.65) {
      return false;
    }

    var closeSamples = 0;
    var totalSamples = 0;
    for (var distance = 0.0; distance <= shorterMeters; distance += 75) {
      final position = RouteGeometry.positionAtDistance(shorter, 0, distance);
      final point = RouteGeometry.pointAtPosition(shorter, position);
      final projection = RouteGeometry.projectOntoRoute(point, longer);
      totalSamples++;
      if (projection != null && projection.distanceMeters <= 60) {
        closeSamples++;
      }
    }
    final endProjection = RouteGeometry.projectOntoRoute(shorter.last, longer);
    totalSamples++;
    if (endProjection != null && endProjection.distanceMeters <= 60) {
      closeSamples++;
    }
    return totalSamples > 0 && closeSamples / totalSamples >= 0.7;
  }

  static int _compareMetrics(
    double effortA,
    double walkingA,
    int transfersA,
    int fareA,
    int timeA,
    double effortB,
    double walkingB,
    int transfersB,
    int fareB,
    int timeB,
  ) {
    final effortComparison = effortA.compareTo(effortB);
    if (effortComparison != 0) return effortComparison;
    final walkingComparison = walkingA.compareTo(walkingB);
    if (walkingComparison != 0) return walkingComparison;
    final timeComparison = timeA.compareTo(timeB);
    if (timeComparison != 0) return timeComparison;
    final transferComparison = transfersA.compareTo(transfersB);
    if (transferComparison != 0) return transferComparison;
    return fareA.compareTo(fareB);
  }

  static TripLeg _walkLeg(
    LatLng from,
    LatLng to,
    String fromName,
    String toName,
  ) {
    final estimate = WalkingRouteService.estimatedStreetPath(from, to);
    final roundedMeters = estimate.distanceMeters.round();
    final minutes = (estimate.durationSeconds / 60).round();
    return TripLeg(
      mode: TransitMode.walk,
      fromName: fromName,
      toName: toName,
      instruction:
          'Walk $roundedMeters m ($minutes min) via approximate streets '
          'to $toName',
      path: estimate.points,
      distanceKm: estimate.distanceMeters / 1000,
      estimatedTimeMin: minutes,
      fare: 0,
      isEstimatedStreetPath: true,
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
    final walkingLeg = _walkLeg(from, to, 'Origin', 'Destination');
    return TripOption(
      id: 'WALK_ONLY',
      legs: [walkingLeg],
      category: 'Walking only',
      fareBreakdown: FareBreakdown(
        totalFare: 0,
        regularTotalFare: 0,
        discountedTotalFare: 0,
        passengerType: passengerType,
        jeepneyLegFares: const [],
      ),
      totalTimeMin: walkingLeg.estimatedTimeMin,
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
