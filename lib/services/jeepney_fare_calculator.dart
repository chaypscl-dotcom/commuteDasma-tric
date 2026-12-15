import '../models/trip_models.dart';

class JeepneyFareCalculator {
  const JeepneyFareCalculator._();

  static const double baseDistanceKm = 4.0;
  static const double regularMinimumFare = 14.0;
  static const double discountedMinimumFare = 12.0;
  static const double modernRegularMinimumFare = 17.0;
  static const double modernDiscountedMinimumFare = 14.0;
  static const double regularSucceedingRatePerKm = 2.0;
  static const double discountedSucceedingRatePerKm = 1.6;

  static int calculateFare(
    double distanceKm, {
    PassengerFareType passengerType = PassengerFareType.regular,
    bool isModern = false,
  }) {
    final isDiscounted = passengerType != PassengerFareType.regular;
    final minimumFare = isModern
        ? (isDiscounted
              ? modernDiscountedMinimumFare
              : modernRegularMinimumFare)
        : (isDiscounted ? discountedMinimumFare : regularMinimumFare);
    final extraKm = (distanceKm - baseDistanceKm).clamp(0.0, double.infinity);
    final succeedingRate = isDiscounted
        ? discountedSucceedingRatePerKm
        : regularSucceedingRatePerKm;
    return (minimumFare + extraKm * succeedingRate).round();
  }
}
