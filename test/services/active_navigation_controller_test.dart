import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/models/trip_models.dart';
import 'package:commutedasma/services/active_navigation_controller.dart';

void main() {
  group('ActiveNavigationController', () {
    test('classifies access, transfer, and destination walking legs', () {
      final legs = [
        _leg(TransitMode.walk),
        _leg(TransitMode.jeepney),
        _leg(TransitMode.walk),
        _leg(TransitMode.jeepney),
        _leg(TransitMode.walk),
      ];

      expect(
        ActiveNavigationController.phaseForLeg(legs, 0),
        NavigationPhase.walkingToBoard,
      );
      expect(
        ActiveNavigationController.phaseForLeg(legs, 1),
        NavigationPhase.ridingJeepney,
      );
      expect(
        ActiveNavigationController.phaseForLeg(legs, 2),
        NavigationPhase.transferWalking,
      );
      expect(
        ActiveNavigationController.phaseForLeg(legs, 4),
        NavigationPhase.walkingToDestination,
      );
    });

    test('projects a fix forward and classifies Para proximity', () {
      final path = [const LatLng(0, 0), const LatLng(0, 0.01)];
      final progress = ActiveNavigationController.projectFix(
        point: const LatLng(0.00001, 0.0075),
        path: path,
        minimumPosition: 0.7,
        riding: true,
        paraPosition: 0.008,
      );

      expect(progress, isNotNull);
      expect(progress!.isOnRoute, isTrue);
      expect(progress.projection.routePosition, greaterThanOrEqualTo(0.7));
      expect(progress.remainingMeters, lessThan(80));
      expect(progress.paraAlertLevel, 2);
    });

    test('does not show a Para alert when the leg has no Para position', () {
      final progress = ActiveNavigationController.projectFix(
        point: const LatLng(0, 0.009),
        path: const [LatLng(0, 0), LatLng(0, 0.01)],
        minimumPosition: 0,
        riding: true,
      );

      expect(progress, isNotNull);
      expect(progress!.paraAlertLevel, 0);
    });
  });
}

TripLeg _leg(TransitMode mode) {
  return TripLeg(
    mode: mode,
    fromName: 'A',
    toName: 'B',
    instruction: '',
    path: const [LatLng(0, 0), LatLng(0, 0.01)],
    distanceKm: 1,
    estimatedTimeMin: 5,
    fare: mode == TransitMode.jeepney ? 14 : 0,
  );
}
