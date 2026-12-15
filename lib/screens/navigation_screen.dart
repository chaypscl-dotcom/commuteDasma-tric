import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/transit_models.dart';
import '../models/trip_models.dart';
import '../services/active_navigation_controller.dart';
import '../services/jeepney_fare_calculator.dart';
import '../services/route_geometry.dart';
import '../services/walking_route_service.dart';

class NavigationScreen extends StatefulWidget {
  final TripOption option;
  final String fromName;
  final String toName;
  final LatLng fromPoint;
  final LatLng toPoint;

  const NavigationScreen({
    super.key,
    required this.option,
    required this.fromName,
    required this.toName,
    required this.fromPoint,
    required this.toPoint,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  static const double _arrivalMeters = 25;

  late TripOption _journeyOption;
  late NavigationPhase _phase;
  int _legIndex = 0;
  double _remainingMeters = 0;
  double _paraOffsetMeters = 0;
  double? _lastProgressPosition;
  int _paraAlertLevel = 0;
  LatLng? _devicePoint;
  LatLng? _snappedPoint;
  DateTime? _lastFixAt;
  DateTime? _trackingStartedAt;
  StreamSubscription<Position>? _positionSubscription;
  Timer? _simulationTimer;
  Timer? _gpsWatchdog;
  bool _isSimulating = false;
  double _simulationMeters = 0;
  String _locationStatus = 'Checking GPS…';
  String? _locationError;

  TripLeg get _activeLeg => _journeyOption.legs[_legIndex];

  @override
  void initState() {
    super.initState();
    _journeyOption = widget.option;
    _phase = _phaseForLeg(_legIndex);
    _remainingMeters = RouteGeometry.measure(_geometryForLeg(_legIndex));
    _startLocationUpdates();
    _gpsWatchdog = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _checkGpsStaleness(),
    );
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _simulationTimer?.cancel();
    _gpsWatchdog?.cancel();
    super.dispose();
  }

  NavigationPhase _phaseForLeg(int index) {
    return ActiveNavigationController.phaseForLeg(_journeyOption.legs, index);
  }

  Future<void> _startLocationUpdates() async {
    if (!mounted || _isSimulating) return;
    setState(() {
      _locationError = null;
      _locationStatus = 'Checking GPS…';
    });

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted || _isSimulating) return;
      if (!serviceEnabled) {
        _setLocationError('Location services are disabled.');
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted || _isSimulating) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _setLocationError(
          permission == LocationPermission.deniedForever
              ? 'Location permission is permanently denied.'
              : 'Location permission was denied.',
        );
        return;
      }

      await _positionSubscription?.cancel();
      if (!mounted || _isSimulating) return;
      _positionSubscription =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            ),
          ).listen(
            _handlePosition,
            onError: (Object error) {
              _setLocationError('GPS stream error: $error');
            },
          );
      _trackingStartedAt = DateTime.now();
      if (mounted) {
        setState(() => _locationStatus = 'Waiting for GPS fix…');
      }
    } catch (error) {
      _setLocationError('Unable to start GPS tracking: $error');
    }
  }

  void _setLocationError(String message) {
    if (!mounted) return;
    setState(() {
      _locationError = message;
      _locationStatus = 'GPS unavailable';
    });
  }

  void _checkGpsStaleness() {
    if (!mounted || _isSimulating) return;
    final lastFix = _lastFixAt ?? _trackingStartedAt;
    if (lastFix != null &&
        DateTime.now().difference(lastFix) > const Duration(seconds: 12) &&
        _locationStatus != 'GPS fix is stale — waiting for an update') {
      setState(() {
        _locationStatus = 'GPS fix is stale — waiting for an update';
      });
    }
  }

  void _handlePosition(Position position) {
    _lastFixAt = position.timestamp;
    _processLocation(
      LatLng(position.latitude, position.longitude),
      accuracyMeters: position.accuracy,
    );
  }

  void _processLocation(LatLng point, {double? accuracyMeters}) {
    if (!mounted || _phase == NavigationPhase.arrived) return;

    var shouldAdvance = false;
    setState(() {
      _devicePoint = point;
      _locationStatus = _isSimulating
          ? 'Simulated route playback'
          : accuracyMeters != null && accuracyMeters > 100
          ? 'GPS fix has low accuracy'
          : 'GPS tracking active';

      final leg = _activeLeg;
      final path = _geometryForLeg(_legIndex);
      if (path.length < 2) return;

      final isRide = leg.mode == TransitMode.jeepney;
      final progressPath = isRide ? (leg.routePath ?? path) : path;
      final minimumPosition =
          _lastProgressPosition ?? (isRide ? leg.boardingPosition ?? 0 : 0);
      final progress = ActiveNavigationController.projectFix(
        point: point,
        path: progressPath,
        minimumPosition: minimumPosition,
        riding: isRide,
        paraPosition: isRide ? _activeParaPosition(leg) : null,
      );
      if (progress == null) return;
      if (!progress.isOnRoute) {
        _locationStatus = 'GPS is off route — reacquiring position';
        _snappedPoint = null;
        return;
      }

      _snappedPoint = progress.projection.point;
      _lastProgressPosition = progress.projection.routePosition;
      if (isRide) {
        _remainingMeters = progress.remainingMeters;
        _paraAlertLevel = math.max(_paraAlertLevel, progress.paraAlertLevel);
        shouldAdvance = _isSimulating && _remainingMeters <= 5;
      } else {
        _remainingMeters = progress.remainingMeters;
        shouldAdvance = _remainingMeters <= _arrivalMeters;
      }
    });
    if (shouldAdvance) _advanceLeg();
  }

  void _advanceLeg() {
    if (!mounted) return;
    if (_phase == NavigationPhase.ridingJeepney &&
        _paraOffsetMeters.abs() >= 0.5) {
      _journeyOption = _optionWithAdjustedPara();
      _paraOffsetMeters = 0;
    }
    if (_legIndex >= _journeyOption.legs.length - 1) {
      _simulationTimer?.cancel();
      setState(() {
        _phase = NavigationPhase.arrived;
        _locationStatus = 'Trip complete';
      });
      return;
    }

    setState(() {
      _legIndex++;
      _phase = _phaseForLeg(_legIndex);
      _paraOffsetMeters = 0;
      _lastProgressPosition = null;
      _paraAlertLevel = 0;
      _simulationMeters = 0;
      _remainingMeters = RouteGeometry.measure(_geometryForLeg(_legIndex));
    });
  }

  List<LatLng> _geometryForLeg(int index) {
    final leg = _journeyOption.legs[index];
    if (leg.mode == TransitMode.jeepney &&
        leg.routePath != null &&
        leg.boardingPosition != null &&
        leg.alightingPosition != null) {
      return RouteGeometry.slice(
        leg.routePath!,
        leg.boardingPosition!,
        index == _legIndex
            ? _activeParaPosition(leg) ?? leg.alightingPosition!
            : leg.alightingPosition!,
      );
    }
    return leg.path;
  }

  double? _activeParaPosition(TripLeg leg) {
    final route = leg.routePath;
    final originalPosition = leg.alightingPosition;
    if (route == null || originalPosition == null) return null;
    final nudged = RouteGeometry.positionAtDistance(
      route,
      originalPosition,
      _paraOffsetMeters,
    );
    return math.max(leg.boardingPosition ?? 0, nudged);
  }

  LatLng? _currentParaPoint(TripLeg leg) {
    final route = leg.routePath;
    final position = _activeParaPosition(leg);
    if (route == null || position == null) return leg.paraPoint;
    return RouteGeometry.pointAtPosition(route, position);
  }

  LatLng _walkTargetAfterRide(int rideIndex) {
    for (var i = rideIndex + 1; i < _journeyOption.legs.length; i++) {
      final leg = _journeyOption.legs[i];
      if (leg.mode == TransitMode.jeepney) return leg.path.first;
      if (leg.mode == TransitMode.walk) return leg.path.last;
    }
    return widget.toPoint;
  }

  int? _walkLegAfterRide(int rideIndex) {
    for (var i = rideIndex + 1; i < _journeyOption.legs.length; i++) {
      final leg = _journeyOption.legs[i];
      if (leg.mode == TransitMode.jeepney) return null;
      if (leg.mode == TransitMode.walk) return i;
    }
    return null;
  }

  TripOption _optionWithAdjustedPara() {
    if (_phase != NavigationPhase.ridingJeepney ||
        _paraOffsetMeters.abs() < 0.5) {
      return _journeyOption;
    }
    final leg = _activeLeg;
    final route = leg.routePath;
    final startPosition = leg.boardingPosition;
    final paraPosition = _activeParaPosition(leg);
    if (route == null || startPosition == null || paraPosition == null) {
      return _journeyOption;
    }

    final paraPoint = RouteGeometry.pointAtPosition(route, paraPosition);
    final ridePath = RouteGeometry.slice(route, startPosition, paraPosition);
    final rideDistanceMeters = RouteGeometry.measure(ridePath);
    final rideDistanceKm = rideDistanceMeters / 1000;
    final passengerType = _journeyOption.fareBreakdown.passengerType;
    final rideFare = JeepneyFareCalculator.calculateFare(
      rideDistanceKm,
      passengerType: passengerType,
      isModern: leg.isModern,
    );
    final rideDuration = (rideDistanceKm / 15 * 60).round();
    final walkTarget = _walkTargetAfterRide(_legIndex);
    final walkRoute = WalkingRouteService.estimatedStreetPath(
      paraPoint,
      walkTarget,
    );
    final walkDistanceMeters = walkRoute.distanceMeters;
    final walkDuration = (walkRoute.durationSeconds / 60).round();
    final walkIndex = _walkLegAfterRide(_legIndex);
    final legs = [..._journeyOption.legs];
    final hasNextRide = _journeyOption.legs
        .skip(_legIndex + 1)
        .any((item) => item.mode == TransitMode.jeepney);
    legs[_legIndex] = leg.copyWith(
      path: ridePath,
      distanceKm: rideDistanceKm,
      estimatedTimeMin: rideDuration,
      fare: rideFare,
      alightingCoordIndex: paraPosition.floor(),
      alightingPosition: paraPosition,
      paraPoint: paraPoint,
      distanceFromRouteMeters: walkDistanceMeters,
      paraLabel: hasNextRide
          ? 'Alight here to transfer${leg.paraLandmark == null ? '' : ' near ${leg.paraLandmark}'}'
          : 'Para here${leg.paraLandmark == null ? '' : ' near ${leg.paraLandmark}'} (~${walkDistanceMeters.round()}m walk to destination)',
    );
    var previousWalkDuration = 0;
    if (walkIndex != null) {
      final walkLeg = legs[walkIndex];
      previousWalkDuration = walkLeg.estimatedTimeMin;
      legs[walkIndex] = walkLeg.copyWith(
        path: walkRoute.points,
        distanceKm: walkDistanceMeters / 1000,
        estimatedTimeMin: walkDuration,
        instruction:
            'Walk ${walkDistanceMeters.round()} m ($walkDuration min) '
            'via approximate streets to ${walkLeg.toName}',
        isEstimatedStreetPath: true,
      );
    } else if (walkDistanceMeters > 0.5) {
      legs.insert(
        _legIndex + 1,
        TripLeg(
          mode: TransitMode.walk,
          fromName: 'Alighting point',
          toName: hasNextRide ? 'Next jeepney boarding point' : widget.toName,
          instruction: hasNextRide
              ? 'Walk ${walkDistanceMeters.round()} m ($walkDuration min) '
                    'via approximate streets to the next jeepney'
              : 'Walk ${walkDistanceMeters.round()} m ($walkDuration min) '
                    'via approximate streets to ${widget.toName}',
          path: walkRoute.points,
          distanceKm: walkDistanceMeters / 1000,
          estimatedTimeMin: walkDuration,
          fare: 0,
          isEstimatedStreetPath: true,
        ),
      );
    }

    final jeepneyLegs = legs
        .where((item) => item.mode == TransitMode.jeepney)
        .toList();
    final selectedFares = jeepneyLegs.map((item) => item.fare).toList();
    final regularTotal = jeepneyLegs.fold<int>(
      0,
      (sum, item) =>
          sum +
          JeepneyFareCalculator.calculateFare(
            item.distanceKm,
            isModern: item.isModern,
          ),
    );
    final discountedTotal = jeepneyLegs.fold<int>(
      0,
      (sum, item) =>
          sum +
          JeepneyFareCalculator.calculateFare(
            item.distanceKm,
            passengerType: PassengerFareType.student,
            isModern: item.isModern,
          ),
    );
    final totalTime =
        _journeyOption.totalTimeMin -
        leg.estimatedTimeMin -
        previousWalkDuration +
        rideDuration +
        (walkDistanceMeters > 0.5 ? walkDuration : 0);

    return _journeyOption.copyWith(
      legs: legs,
      fareBreakdown: FareBreakdown(
        totalFare: selectedFares.fold<int>(0, (sum, fare) => sum + fare),
        regularTotalFare: regularTotal,
        discountedTotalFare: discountedTotal,
        passengerType: passengerType,
        jeepneyLegFares: selectedFares,
      ),
      totalTimeMin: totalTime,
    );
  }

  void _onParaNudge(double value) {
    setState(() {
      _paraOffsetMeters = value;
      _paraAlertLevel = 0;
      final path = _geometryForLeg(_legIndex);
      final currentPosition = _lastProgressPosition;
      final paraPosition = _activeParaPosition(_activeLeg);
      if (currentPosition != null && paraPosition != null) {
        _remainingMeters = currentPosition >= paraPosition
            ? 0
            : RouteGeometry.distanceBetweenPositions(
                _activeLeg.routePath!,
                currentPosition,
                paraPosition,
              );
        if (_remainingMeters <=
            ActiveNavigationController.urgentParaThresholdMeters) {
          _paraAlertLevel = 2;
        }
      } else {
        _remainingMeters = RouteGeometry.measure(path);
      }
    });
  }

  Future<void> _toggleSimulation() async {
    if (_isSimulating) {
      _simulationTimer?.cancel();
      setState(() {
        _isSimulating = false;
        _locationStatus = 'Resuming GPS tracking…';
      });
      await _startLocationUpdates();
      return;
    }

    await _positionSubscription?.cancel();
    if (!mounted) return;
    setState(() {
      _isSimulating = true;
      _locationError = null;
      _locationStatus = 'Simulated route playback';
      _simulationMeters = 0;
      _lastProgressPosition = _activeLeg.mode == TransitMode.jeepney
          ? _activeLeg.boardingPosition
          : 0;
    });
    _simulationTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _simulateStep(),
    );
  }

  void _simulateStep() {
    if (!mounted || !_isSimulating || _phase == NavigationPhase.arrived) return;
    final path = RouteGeometry.densify(_geometryForLeg(_legIndex));
    if (path.length < 2) {
      _advanceLeg();
      return;
    }
    final speedMetersPerSecond = _activeLeg.mode == TransitMode.jeepney
        ? 6.0
        : 1.25;
    _simulationMeters += speedMetersPerSecond * 0.25;
    final totalMeters = RouteGeometry.measure(path);
    final progress = math.min(_simulationMeters, totalMeters);
    final position = RouteGeometry.positionAtDistance(path, 0, progress);
    final simulatedPoint = RouteGeometry.pointAtPosition(path, position);
    _processLocation(simulatedPoint);
  }

  void _advanceManually() {
    if (_phase == NavigationPhase.arrived) {
      Navigator.of(context).pop();
      return;
    }
    _advanceLeg();
  }

  String _phaseTitle() {
    switch (_phase) {
      case NavigationPhase.walkingToBoard:
        return 'Walk to your boarding point';
      case NavigationPhase.ridingJeepney:
        return 'Riding jeepney · ${_activeLeg.placard ?? 'Jeepney'}';
      case NavigationPhase.transferWalking:
        return 'Walk to your next jeepney';
      case NavigationPhase.walkingToDestination:
        return 'Walk to your destination';
      case NavigationPhase.arrived:
        return 'You have arrived';
    }
  }

  String _actionLabel() {
    switch (_phase) {
      case NavigationPhase.walkingToBoard:
        return 'I have boarded';
      case NavigationPhase.ridingJeepney:
        return 'I have alighted';
      case NavigationPhase.transferWalking:
        return 'I have boarded the next jeepney';
      case NavigationPhase.walkingToDestination:
        return 'Finish trip';
      case NavigationPhase.arrived:
        return 'Done';
    }
  }

  String _distanceLabel(double meters) {
    if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(1)} km';
    return '${meters.round()} m';
  }

  String _directionHint() {
    final current = _devicePoint;
    final path = _geometryForLeg(_legIndex);
    if (current == null || path.length < 2) {
      return 'Follow the highlighted path';
    }
    final target = _phase == NavigationPhase.ridingJeepney
        ? _currentParaPoint(_activeLeg) ?? path.last
        : path.last;
    final bearing = Geolocator.bearingBetween(
      current.latitude,
      current.longitude,
      target.latitude,
      target.longitude,
    );
    const directions = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final index = (((bearing % 360 + 360) % 360) / 45).round() % 8;
    return 'Head ${directions[index]} toward ${_activeLeg.toName}';
  }

  TripOption get _displayOption => _optionWithAdjustedPara();

  @override
  Widget build(BuildContext context) {
    final displayOption = _displayOption;
    final activeLeg = displayOption.legs[_legIndex];
    final alertText = _phase == NavigationPhase.ridingJeepney
        ? _paraAlertLevel >= 2
              ? 'PARA NA! Alight now'
              : _paraAlertLevel == 1
              ? 'Approaching Para spot · ${_distanceLabel(_remainingMeters)} left'
              : 'Para spot in ${_distanceLabel(_remainingMeters)}'
        : _directionHint();
    final alertColor = _paraAlertLevel >= 2
        ? Colors.red.shade700
        : _paraAlertLevel == 1
        ? Colors.deepOrange
        : const Color(0xFF006C3B);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text(
          'Active commute',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.white,
        actions: [
          TextButton.icon(
            onPressed: _toggleSimulation,
            icon: Icon(
              _isSimulating ? Icons.stop_circle_outlined : Icons.play_circle,
            ),
            label: Text(_isSimulating ? 'Stop demo' : 'Simulate ride'),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: _devicePoint ?? widget.fromPoint,
              initialZoom: 15.5,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.commutedasma.app.v1',
              ),
              PolylineLayer(
                polylines: [
                  for (var i = 0; i < displayOption.legs.length; i++)
                    Polyline(
                      points: RouteGeometry.densify(
                        i == _legIndex
                            ? _geometryForLeg(i)
                            : displayOption.legs[i].path,
                      ),
                      color: displayOption.legs[i].mode == TransitMode.walk
                          ? displayOption.legs[i].isEstimatedStreetPath
                                ? Colors.grey
                                : Colors.blue.shade600
                          : i == _legIndex
                          ? Colors.deepOrange
                          : const Color(0xFF006C3B),
                      strokeWidth: i == _legIndex ? 6 : 4,
                      pattern: displayOption.legs[i].mode == TransitMode.walk
                          ? StrokePattern.dashed(segments: const [10, 8])
                          : const StrokePattern.solid(),
                    ),
                  if (_devicePoint != null &&
                      _snappedPoint != null &&
                      _devicePoint != _snappedPoint)
                    Polyline(
                      points: [_devicePoint!, _snappedPoint!],
                      color: Colors.blue.withValues(alpha: 0.6),
                      strokeWidth: 2,
                      pattern: StrokePattern.dashed(segments: const [4, 4]),
                    ),
                ],
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: widget.fromPoint,
                    width: 30,
                    height: 36,
                    child: const Icon(
                      Icons.trip_origin,
                      color: Color(0xFF006C3B),
                      size: 26,
                    ),
                  ),
                  Marker(
                    point: widget.toPoint,
                    width: 36,
                    height: 42,
                    child: const Icon(
                      Icons.location_on,
                      color: Colors.red,
                      size: 34,
                    ),
                  ),
                  for (var i = 0; i < displayOption.legs.length; i++)
                    if (displayOption.legs[i].mode == TransitMode.jeepney &&
                        displayOption.legs[i].paraPoint != null)
                      Marker(
                        point: displayOption.legs[i].paraPoint!,
                        width: 42,
                        height: 42,
                        child: Tooltip(
                          message:
                              displayOption.legs[i].paraLabel ?? 'Para here',
                          child: Icon(
                            Icons.flag_circle,
                            color: i == _legIndex
                                ? alertColor
                                : Colors.deepOrange,
                            size: 36,
                          ),
                        ),
                      ),
                  if (_devicePoint != null)
                    Marker(
                      point: _devicePoint!,
                      width: 36,
                      height: 36,
                      child: const Icon(
                        Icons.my_location,
                        color: Colors.blue,
                        size: 28,
                      ),
                    ),
                  if (_snappedPoint != null)
                    Marker(
                      point: _snappedPoint!,
                      width: 20,
                      height: 20,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.lightBlueAccent,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (_phase == NavigationPhase.ridingJeepney && _paraAlertLevel > 0)
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: alertColor,
                  elevation: 5,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.campaign,
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            alertText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 12),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _phase == NavigationPhase.ridingJeepney
                              ? Icons.directions_bus
                              : _phase == NavigationPhase.arrived
                              ? Icons.check_circle
                              : Icons.directions_walk,
                          color: alertColor,
                          size: 26,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _phaseTitle(),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '₱${displayOption.totalFare}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF006C3B),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_phase == NavigationPhase.ridingJeepney) ...[
                      Text(
                        [
                          activeLeg.placard ?? 'Jeepney',
                          if (activeLeg.bound != null) activeLeg.bound!,
                          if (activeLeg.via != null) 'via ${activeLeg.via}',
                        ].join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.flag_rounded,
                            color: Colors.deepOrange,
                            size: 18,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              activeLeg.paraLabel ?? 'Para / alight here',
                              style: TextStyle(
                                color: alertColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${_distanceLabel(_remainingMeters)} left',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: _rideProgress(activeLeg),
                        color: alertColor,
                        backgroundColor: Colors.grey.shade200,
                      ),
                      if (activeLeg.routePath != null &&
                          activeLeg.alightingPosition != null)
                        Row(
                          children: [
                            const Text(
                              'Earlier',
                              style: TextStyle(fontSize: 11),
                            ),
                            Expanded(
                              child: Slider(
                                min: -300,
                                max: 300,
                                divisions: 60,
                                value: _paraOffsetMeters.clamp(-300, 300),
                                label:
                                    '${_paraOffsetMeters.round()}m from suggested Para',
                                onChanged: _onParaNudge,
                              ),
                            ),
                            const Text('Later', style: TextStyle(fontSize: 11)),
                          ],
                        ),
                    ] else if (_phase != NavigationPhase.arrived) ...[
                      Text(
                        '${_distanceLabel(_remainingMeters)} remaining · ${_directionHint()}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _walkProgress(),
                        color: const Color(0xFF006C3B),
                        backgroundColor: Colors.grey.shade200,
                      ),
                      if (_phase == NavigationPhase.transferWalking)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Next jeepney: ${_nextJeepney()?.placard ?? 'watch for your next route'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF006C3B),
                            ),
                          ),
                        ),
                    ] else ...[
                      Text(
                        '${displayOption.legs.length} itinerary steps · estimated fare ₱${displayOption.totalFare}',
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          _isSimulating
                              ? Icons.play_circle_outline
                              : _locationError == null
                              ? Icons.gps_fixed
                              : Icons.gps_off,
                          size: 17,
                          color: _locationError == null
                              ? Colors.green
                              : Colors.orange,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _locationError ?? _locationStatus,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        if (_locationError != null && !_isSimulating)
                          TextButton(
                            onPressed: _startLocationUpdates,
                            child: const Text('Retry'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _advanceManually,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _paraAlertLevel >= 2
                              ? Colors.red.shade700
                              : const Color(0xFF006C3B),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 48),
                        ),
                        child: Text(
                          _phase == NavigationPhase.ridingJeepney &&
                                  _paraAlertLevel >= 2
                              ? 'PARA NA! I have alighted'
                              : _actionLabel(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _rideProgress(TripLeg leg) {
    final route = leg.routePath;
    final start = leg.boardingPosition;
    final end = _activeParaPosition(leg);
    if (route == null || start == null || end == null) return 0;
    final total = RouteGeometry.distanceBetweenPositions(route, start, end);
    if (total <= 0) return 1;
    final remaining = _remainingMeters.clamp(0, total);
    return (1 - remaining / total).clamp(0.0, 1.0);
  }

  double _walkProgress() {
    final path = _geometryForLeg(_legIndex);
    final total = RouteGeometry.measure(path);
    if (total <= 0) return 1;
    return (1 - _remainingMeters / total).clamp(0.0, 1.0);
  }

  TripLeg? _nextJeepney() {
    for (final leg in _journeyOption.legs.skip(_legIndex + 1)) {
      if (leg.mode == TransitMode.jeepney) return leg;
    }
    return null;
  }
}
