import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../models/transit_models.dart';

class NavigationScreen extends StatelessWidget {
  final CommuteOption option;
  final String fromName;
  final String toName;

  const NavigationScreen({
    super.key,
    required this.option,
    required this.fromName,
    required this.toName,
  });

  @override
  Widget build(BuildContext context) {
    final firstSegment = option.segments.first;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Live Map view
          FlutterMap(
            options: MapOptions(
              initialCenter: firstSegment.path.first,
              initialZoom: 16.0,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.commutedasma.app.v1',
              ),
              PolylineLayer(
                polylines: option.segments.map((s) {
                  return Polyline(
                    points: s.path,
                    color: s.mode == TransitMode.walk ? Colors.grey : const Color(0xFF006C3B),
                    strokeWidth: 6.0,
                  );
                }).toList(),
              ),
            ],
          ),

          // Top Navigation Guide Banner
          SafeArea(
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF006C3B),
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10)],
              ),
              child: Row(
                children: [
                  const Icon(Icons.directions_walk_rounded, color: Colors.amber, size: 36),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Walk ${firstSegment.distanceKm} km',
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Head towards ${firstSegment.toName}',
                          style: const TextStyle(color: Colors.white70, fontSize: 14),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Trip Info Sheet
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${option.totalTimeMin.toStringAsFixed(0)} min',
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Color(0xFF006C3B)),
                          ),
                          Text(
                            '$fromName to $toName',
                            style: const TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        ],
                      ),
                      Text(
                        '₱${option.totalFare.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.black87),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('End Navigation', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
