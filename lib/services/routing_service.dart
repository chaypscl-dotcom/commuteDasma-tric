import 'package:latlong2/latlong.dart';

import '../models/trip_models.dart';
import 'jeepney_routing_service.dart';

class RoutingService {
  final JeepneyRoutingService _jeepneyRoutingService = JeepneyRoutingService();

  Future<void> init() async {
    await _jeepneyRoutingService.init();
  }

  Future<List<TripOption>> findRoutes(
    LatLng from,
    LatLng to, {
    PassengerFareType passengerType = PassengerFareType.regular,
  }) async {
    return _jeepneyRoutingService.findJeepneyRoutes(
      from,
      to,
      passengerType: passengerType,
    );
  }
}
