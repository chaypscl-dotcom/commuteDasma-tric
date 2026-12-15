import 'package:commutedasma/models/trip_models.dart';
import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/widgets/route_result_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows alternate placards for grouped routes', (tester) async {
    const option = TripOption(
      id: 'grouped-route',
      legs: [
        TripLeg(
          mode: TransitMode.walk,
          fromName: 'Origin',
          toName: 'Boarding',
          instruction: 'Walk 420 m (6 min) via streets to boarding',
          path: [],
          distanceKm: 0.42,
          estimatedTimeMin: 6,
          fare: 0,
        ),
      ],
      category: 'Direct Jeepney',
      fareBreakdown: FareBreakdown(
        totalFare: 14,
        regularTotalFare: 14,
        discountedTotalFare: 12,
        passengerType: PassengerFareType.regular,
        jeepneyLegFares: [14],
      ),
      totalTimeMin: 20,
      transferCount: 0,
      alternativePlacards: ['DBB-C'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RouteResultCard(option: option, onSelect: () {}),
        ),
      ),
    );

    expect(find.text('Also valid: DBB-C'), findsOneWidget);
    expect(find.text('Walk 420 m total'), findsOneWidget);
  });
}
