import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

TileLayer commuteTileLayer({int keepBuffer = 1, int panBuffer = 0}) {
  return TileLayer(
    urlTemplate:
        'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
    fallbackUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    userAgentPackageName: 'com.example.commutedasma',
    tileProvider: NetworkTileProvider(
      headers: const {
        'User-Agent':
            'CommuteDasma/1.0.0 (Android; com.example.commutedasma)',
      },
      silenceExceptions: true,
    ),
    keepBuffer: keepBuffer,
    panBuffer: panBuffer,
  );
}

Widget commuteMapAttribution() {
  return IgnorePointer(
    child: Align(
      alignment: Alignment.bottomRight,
      child: Container(
        margin: const EdgeInsets.all(4),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        color: Colors.white.withValues(alpha: 0.85),
        child: const Text(
          '© OpenStreetMap contributors · © CARTO',
          style: TextStyle(fontSize: 10, color: Colors.black87),
        ),
      ),
    ),
  );
}
