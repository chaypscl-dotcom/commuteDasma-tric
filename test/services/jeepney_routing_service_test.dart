import 'dart:convert';

import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/models/trip_models.dart';
import 'package:commutedasma/services/jeepney_routing_service.dart';
import 'package:commutedasma/services/walking_route_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uses the forward slice of a directional jeepney asset', () async {
    final service = JeepneyRoutingService(
      walkingRouteService: WalkingRouteService(
        client: MockClient((request) async {
          final coordinatePair = request.url.path
              .split('/')
              .last
              .split(';')
              .map((coordinate) {
                final values = coordinate.split(',');
                return [double.parse(values[0]), double.parse(values[1])];
              })
              .toList();
          final start = LatLng(
            coordinatePair.first[1],
            coordinatePair.first[0],
          );
          final end = LatLng(coordinatePair.last[1], coordinatePair.last[0]);
          final distanceMeters = const Distance().as(
            LengthUnit.Meter,
            start,
            end,
          );
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'distance': distanceMeters,
                  'duration': distanceMeters / 1.25,
                  'geometry': {'coordinates': coordinatePair},
                },
              ],
            }),
            200,
          );
        }),
        endpoint: Uri.parse('https://router.example'),
      ),
    );
    final options = await service.findJeepneyRoutes(
      const LatLng(14.299998, 120.957768),
      const LatLng(14.320541, 120.98236),
    );
    expect(options.length, lessThanOrEqualTo(3));
    expect(options.every((option) => option.transferCount <= 1), isTrue);
    for (final option in options) {
      final walkLegs = option.legs
          .where((leg) => leg.mode == TransitMode.walk)
          .toList();
      expect(
        walkLegs.every(
          (leg) =>
              !leg.isEstimatedStreetPath &&
              leg.path.length >= 2 &&
              leg.instruction.contains('via streets'),
        ),
        isTrue,
      );
      expect(
        option.totalWalkingMeters,
        closeTo(
          walkLegs.fold(0.0, (total, leg) => total + leg.distanceKm * 1000),
          0.001,
        ),
      );
      final destinationWalkIndex = option.legs.indexWhere(
        (leg) => leg.mode == TransitMode.walk && leg.toName == 'Destination',
      );
      if (destinationWalkIndex >= 0) {
        final lastRide = option.legs
            .take(destinationWalkIndex)
            .lastWhere((leg) => leg.mode == TransitMode.jeepney);
        final destinationWalk = option.legs[destinationWalkIndex];
        expect(
          lastRide.distanceFromRouteMeters,
          closeTo(destinationWalk.distanceKm * 1000, 0.001),
        );
        expect(
          lastRide.paraLabel,
          contains('~${(destinationWalk.distanceKm * 1000).round()}m walk'),
        );
      }
    }
    for (var i = 1; i < options.length; i++) {
      expect(
        options[i - 1].effortScore,
        lessThanOrEqualTo(options[i].effortScore),
      );
    }

    final directRides = options
        .expand((option) => option.legs)
        .where(
          (leg) =>
              leg.mode == TransitMode.jeepney &&
              leg.routeId == 'SM-PALA-PALA-PALIPARAN',
        )
        .toList();

    expect(directRides, isNotEmpty);
    final directRide = directRides.first;
    expect(directRide.path.first.latitude, closeTo(14.299998, 0.00001));
    expect(directRide.path.last.latitude, closeTo(14.320541, 0.00001));
    expect(
      directRide.boardingPosition,
      lessThan(directRide.alightingPosition!),
    );
    expect(directRide.paraPoint, directRide.path.last);
    expect(directRide.routePath, isNotEmpty);

    final transferOptions = await service.findJeepneyRoutes(
      const LatLng(14.285596, 120.993755),
      const LatLng(14.328443, 120.932964),
    );
    expect(
      transferOptions.any(
        (option) =>
            option.transferCount == 1 &&
            option.legs
                    .where((leg) => leg.mode == TransitMode.jeepney)
                    .length ==
                2 &&
            option.legs
                .where((leg) => leg.mode == TransitMode.jeepney)
                .every((leg) => leg.paraPoint != null) &&
            option.legs.any((leg) => leg.mode == TransitMode.walk),
      ),
      isTrue,
    );
  });

  test('SM Dasmariñas to Camella uses a jeepney before walking-only', () async {
    final service = JeepneyRoutingService(
      walkingRouteService: WalkingRouteService(
        client: MockClient((request) async {
          final pair = request.url.path.split('/').last.split(';').map((
            coordinate,
          ) {
            final values = coordinate.split(',');
            return [double.parse(values[0]), double.parse(values[1])];
          }).toList();
          final start = LatLng(pair.first[1], pair.first[0]);
          final end = LatLng(pair.last[1], pair.last[0]);
          final meters = const Distance().as(LengthUnit.Meter, start, end);
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'distance': meters,
                  'duration': meters / 1.25,
                  'geometry': {'coordinates': pair},
                },
              ],
            }),
            200,
          );
        }),
        endpoint: Uri.parse('https://router.example'),
      ),
    );

    const smDasma = LatLng(14.3017, 120.9567);
    const camella = LatLng(14.3070, 120.9850);
    final options = await service.findJeepneyRoutes(
      smDasma,
      camella,
      passengerType: PassengerFareType.regular,
    );

    expect(options, isNotEmpty);
    expect(options.first.category, isNot('Walking only'));
    expect(
      options.first.legs.any(
        (leg) =>
            leg.mode == TransitMode.jeepney &&
            leg.routeId?.contains('PALIPARAN') == true &&
            leg.placard == 'Paliparan',
      ),
      isTrue,
    );
    expect(
      options.first.legs.any((leg) => leg.mode == TransitMode.jeepney),
      isTrue,
    );
    expect(options.first.totalFare, greaterThanOrEqualTo(14));
  });
}
