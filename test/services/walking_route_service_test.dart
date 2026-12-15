import 'dart:convert';

import 'package:commutedasma/services/walking_route_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const start = LatLng(14.30000, 120.95000);
  const end = LatLng(14.30500, 120.95500);

  test(
    'decodes and caches pedestrian routes from the configured router',
    () async {
      var requestCount = 0;
      final service = WalkingRouteService(
        client: MockClient((request) async {
          requestCount++;
          expect(request.url.host, 'router.example');
          expect(request.url.path, contains('/route/v1/driving/'));
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'distance': 620,
                  'duration': 480,
                  'geometry': {
                    'coordinates': [
                      [120.95000, 14.30000],
                      [120.95200, 14.30200],
                      [120.95500, 14.30500],
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
        endpoint: Uri.parse('https://router.example'),
      );

      final first = await service.route(start, end);
      final second = await service.route(start, end);

      expect(first.points, hasLength(3));
      expect(first.distanceMeters, 620);
      expect(first.durationSeconds, 480);
      expect(first.isEstimatedStreetPath, isFalse);
      expect(second.points.first, start);
      expect(requestCount, 1);
    },
  );

  test('marks detoured fallback paths as estimated and caches them', () async {
    var requestCount = 0;
    final service = WalkingRouteService(
      client: MockClient((_) async {
        requestCount++;
        return http.Response('temporarily unavailable', 503);
      }),
      endpoint: Uri.parse('https://router.example'),
    );

    final result = await service.route(start, end);
    final repeated = await service.route(start, end);

    expect(result.isEstimatedStreetPath, isTrue);
    expect(result.points, hasLength(3));
    expect(
      result.distanceMeters,
      closeTo(
        const Distance().as(LengthUnit.Meter, start, end) *
            WalkingRouteService.offlineDetourFactor,
        1,
      ),
    );
    expect(repeated.distanceMeters, result.distanceMeters);
    expect(requestCount, 1);
  });

  test(
    'uses the optional offline graph before the estimated fallback',
    () async {
      var graphCalls = 0;
      final graphPoints = [start, const LatLng(14.302, 120.953), end];
      final service = WalkingRouteService(
        client: MockClient(
          (_) async => http.Response('temporarily unavailable', 503),
        ),
        endpoint: Uri.parse('https://router.example'),
        offlineResolver: (from, to) async {
          graphCalls++;
          return WalkingRouteResult(
            points: [from, ...graphPoints.sublist(1, 2), to],
            distanceMeters: 700,
            durationSeconds: 560,
            isEstimatedStreetPath: false,
          );
        },
      );

      final result = await service.route(start, end);

      expect(result.distanceMeters, 700);
      expect(result.isEstimatedStreetPath, isFalse);
      expect(graphCalls, 1);
    },
  );
}
