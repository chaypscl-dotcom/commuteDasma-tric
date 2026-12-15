import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/models/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('scores ride, walking effort, transfer, and fare costs', () {
    final option = TripOption(
      id: 'effort-test',
      legs: [
        TripLeg(
          mode: TransitMode.walk,
          fromName: 'Origin',
          toName: 'Boarding',
          instruction: 'Walk',
          path: const [LatLng(0, 0), LatLng(0, 0.01)],
          distanceKm: 0.75,
          estimatedTimeMin: 10,
          fare: 0,
        ),
        TripLeg(
          mode: TransitMode.jeepney,
          fromName: 'Boarding',
          toName: 'Destination',
          instruction: 'Ride',
          path: const [LatLng(0, 0), LatLng(0, 0.01)],
          distanceKm: 5,
          estimatedTimeMin: 20,
          fare: 14,
        ),
      ],
      category: 'Direct Jeepney',
      fareBreakdown: const FareBreakdown(
        totalFare: 14,
        regularTotalFare: 14,
        discountedTotalFare: 12,
        passengerType: PassengerFareType.regular,
        jeepneyLegFares: [14],
      ),
      totalTimeMin: 30,
      transferCount: 1,
    );

    expect(option.totalWalkingMeters, 750);
    expect(option.effortScore, closeTo(52.1, 0.001));
    expect(option.copyWith(transferCount: 2).effortScore, closeTo(72.1, 0.001));
  });
}
