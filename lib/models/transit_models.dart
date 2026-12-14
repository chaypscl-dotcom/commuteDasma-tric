import 'package:latlong2/latlong.dart';

enum TransitMode {
  walk,
  jeepney,
  tricycle,
  bus,
  uvExpress,
}

class TransitStop {
  final String id;
  final String name;
  final LatLng location;
  final String? description;

  TransitStop({
    required this.id,
    required this.name,
    required this.location,
    this.description,
  });

  factory TransitStop.fromJson(Map<String, dynamic> json) {
    return TransitStop(
      id: json['id'],
      name: json['name'],
      location: LatLng(json['lat'], json['lng']),
      description: json['description'],
    );
  }
}

class TransitRoute {
  final String id;
  final String name;
  final TransitMode mode;
  final List<String> stopIds;
  final List<LatLng> path;

  TransitRoute({
    required this.id,
    required this.name,
    required this.mode,
    required this.stopIds,
    required this.path,
  });

  factory TransitRoute.fromJson(Map<String, dynamic> json) {
    return TransitRoute(
      id: json['id'],
      name: json['name'],
      mode: _getModeFromString(json['mode']),
      stopIds: List<String>.from(json['stops']),
      path: json['path'] != null
          ? (json['path'] as List).map((p) => LatLng(p[1], p[0])).toList()
          : [],
    );
  }

  static TransitMode _getModeFromString(String mode) {
    switch (mode.toLowerCase()) {
      case 'jeepney':
      case 'traditional_jeep':
        return TransitMode.jeepney;
      case 'tricycle':
        return TransitMode.tricycle;
      case 'bus':
        return TransitMode.bus;
      case 'uvexpress':
        return TransitMode.uvExpress;
      default:
        return TransitMode.walk;
    }
  }
}

class RouteSegment {
  final TransitMode mode;
  final String fromName;
  final String toName;
  final List<LatLng> path;
  final double distanceKm;
  final double estimatedTimeMin;
  final double fare;

  RouteSegment({
    required this.mode,
    required this.fromName,
    required this.toName,
    required this.path,
    required this.distanceKm,
    required this.estimatedTimeMin,
    required this.fare,
  });
}

class CommuteOption {
  final String id;
  final List<RouteSegment> segments;
  final String category; // Recommended, Cheapest, Fastest, Fewest Transfers
  final double totalFare;
  final double totalTimeMin;
  final int transferCount;

  CommuteOption({
    required this.id,
    required this.segments,
    required this.category,
    required this.totalFare,
    required this.totalTimeMin,
    required this.transferCount,
  });
}

class FareRule {
  final TransitMode mode;
  final double baseFare;
  final double baseDistanceKm;
  final double perKmRate;
  final double studentDiscountMultiplier; // e.g., 0.8 for 20% discount

  FareRule({
    required this.mode,
    required this.baseFare,
    required this.baseDistanceKm,
    required this.perKmRate,
    this.studentDiscountMultiplier = 0.8,
  });

  double calculateFare(double distance, {bool isDiscounted = false}) {
    double fare = baseFare;
    if (distance > baseDistanceKm) {
      fare += (distance - baseDistanceKm) * perKmRate;
    }
    return isDiscounted ? fare * studentDiscountMultiplier : fare;
  }
}
