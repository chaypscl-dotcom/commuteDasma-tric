import 'package:flutter/material.dart';

class PlacesScreen extends StatelessWidget {
  const PlacesScreen({super.key});

  final List<Map<String, String>> _places = const [
    {'name': 'SM City Dasmariñas', 'type': 'Major Hub', 'distance': '1.2 km'},
    {'name': 'Kadiwa Public Market', 'type': 'Transfer Station', 'distance': '2.4 km'},
    {'name': 'Dasmariñas Bayan Plaza', 'type': 'City Center', 'distance': '3.1 km'},
    {'name': 'DLSU-D Main Gate', 'type': 'University Campus', 'distance': '0.8 km'},
    {'name': 'Robinsons Dasmariñas', 'type': 'Shopping Mall', 'distance': '1.5 km'},
    {'name': 'WalterMart Dasma', 'type': 'Terminal', 'distance': '4.0 km'},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Nearby Places & Hubs',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 20),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search places in Dasmariñas...',
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                filled: true,
                fillColor: const Color(0xFFF7F9F8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _places.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final place = _places[index];
                return ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.place_rounded, color: Color(0xFF006C3B)),
                  ),
                  title: Text(place['name']!, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${place['type']} • ${place['distance']}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {},
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
