import 'package:latlong2/latlong.dart';

class JeepneyFeature {
  final String routeId;
  final String? direction;
  final String? bound;
  final String? origin;
  final String? destination;
  final String? via;
  final String? operatingHours;
  final bool isModern;
  final String placard;
  final List<LatLng> coordinates;

  JeepneyFeature({
    required this.routeId,
    this.direction,
    this.bound,
    this.origin,
    this.destination,
    this.via,
    this.operatingHours,
    this.isModern = false,
    required this.placard,
    required this.coordinates,
  });

  factory JeepneyFeature.fromJson(Map<String, dynamic> json) {
    final props = json['properties'] as Map<String, dynamic>;
    final geom = json['geometry'] as Map<String, dynamic>;
    final rawCoords = geom['coordinates'] as List;

    List<LatLng> points = [];
    if (geom['type'] == 'LineString') {
      points = rawCoords
          .map(
            (c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
          )
          .toList();
    } else if (geom['type'] == 'MultiLineString') {
      for (var line in rawCoords) {
        for (var c in (line as List)) {
          points.add(
            LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
          );
        }
      }
    }

    String placardText =
        props['placard'] ??
        props['route_name'] ??
        props['route_id'] ??
        'Jeepney Route';
    String routeIdText = props['route_id'] ?? 'JEEP_ROUTE';
    final rawVia = props['via'];
    final viaText = rawVia is List ? rawVia.join(', ') : rawVia?.toString();
    final vehicleType = (props['vehicle_type'] ?? props['jeepney_type'] ?? '')
        .toString()
        .toLowerCase();

    return JeepneyFeature(
      routeId: routeIdText,
      direction: props['direction'],
      bound: props['bound'],
      origin: props['origin'],
      destination: props['destination'],
      via: viaText,
      operatingHours: props['operating_hours']?.toString(),
      isModern:
          props['modern'] == true ||
          props['is_modern'] == true ||
          vehicleType.contains('modern'),
      placard: placardText,
      coordinates: points,
    );
  }
}

class JeepneyRouteFile {
  final String fileName;
  final List<JeepneyFeature> features;

  JeepneyRouteFile({required this.fileName, required this.features});
}
