import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/services/jeepney_routing_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uses the forward slice of a directional jeepney asset', () async {
    final service = JeepneyRoutingService();
    final options = await service.findJeepneyRoutes(
      const LatLng(14.299998, 120.957768),
      const LatLng(14.320541, 120.98236),
    );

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
}
