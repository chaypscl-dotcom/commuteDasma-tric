import 'package:latlong2/latlong.dart';
import '../models/transit_models.dart';
import 'jeepney_routing_service.dart';

class RoutingService {
  final JeepneyRoutingService _jeepneyRoutingService = JeepneyRoutingService();

  Future<void> init() async {
    await _jeepneyRoutingService.init();
  }

  Future<List<CommuteOption>> findRoutes(LatLng from, LatLng to) async {
    return await _jeepneyRoutingService.findJeepneyRoutes(from, to);
  }
}
