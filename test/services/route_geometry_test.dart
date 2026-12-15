import 'package:commutedasma/services/route_geometry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const route = [
    LatLng(14.3000, 120.9300),
    LatLng(14.3000, 120.9320),
    LatLng(14.3010, 120.9340),
  ];

  test('projects to the nearest point along a segment, not a vertex', () {
    final target = const LatLng(14.3010, 120.9310);
    final projection = RouteGeometry.closestPointOnSegment(
      target,
      route[0],
      route[1],
    );

    expect(projection.segmentFraction, closeTo(0.5, 0.001));
    expect(projection.point.latitude, closeTo(14.3000, 0.00001));
    expect(projection.distanceMeters, greaterThan(100));
  });

  test('forward-constrained Para projection never falls behind boarding', () {
    final projection = RouteGeometry.projectOntoRoute(
      const LatLng(14.3000, 120.9305),
      route,
      minimumPosition: 1.25,
    );

    expect(projection, isNotNull);
    expect(projection!.routePosition, greaterThanOrEqualTo(1.25));
  });

  test('densification keeps coordinate order and limits segment length', () {
    final dense = RouteGeometry.densify(route, maximumSegmentMeters: 15);

    expect(dense.length, greaterThan(route.length));
    for (var i = 0; i < dense.length - 1; i++) {
      expect(
        RouteGeometry.measure([dense[i], dense[i + 1]]),
        lessThanOrEqualTo(15.1),
      );
    }
    expect(dense.first, route.first);
    expect(dense.last, route.last);
  });

  test('distance-based Para nudge stays ahead and slices forward', () {
    final paraPosition = RouteGeometry.positionAtDistance(route, 0.5, 50);
    final rideSlice = RouteGeometry.slice(route, 0.5, paraPosition);

    expect(paraPosition, greaterThan(0.5));
    expect(rideSlice.first, RouteGeometry.pointAtPosition(route, 0.5));
    expect(rideSlice.last, RouteGeometry.pointAtPosition(route, paraPosition));
  });
}
