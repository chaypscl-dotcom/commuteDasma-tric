import 'package:flutter/material.dart';

class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Saved Places & Routes',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 20),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Favorite Destinations',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF102A1D)),
          ),
          const SizedBox(height: 12),
          _buildSavedTile(Icons.home_rounded, 'Home', 'DBB-C Dasmariñas City'),
          _buildSavedTile(Icons.work_rounded, 'Work', 'SM City Dasmariñas Admin'),
          _buildSavedTile(Icons.school_rounded, 'School', 'DLSU-D Gate 1'),
          const SizedBox(height: 24),
          const Text(
            'Saved Routes',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF102A1D)),
          ),
          const SizedBox(height: 12),
          _buildRouteTile('DBB-C ➔ Bayan Kadiwa', 'Jeepney • ₱13.00'),
          _buildRouteTile('SM Pala-Pala ➔ Paliparan', 'Jeepney • ₱15.00'),
        ],
      ),
    );
  }

  Widget _buildSavedTile(IconData icon, String title, String subtitle) {
    return Card(
      elevation: 0,
      color: const Color(0xFFF7F9F8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF006C3B)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.star_rounded, color: Colors.amber),
      ),
    );
  }

  Widget _buildRouteTile(String title, String subtitle) {
    return Card(
      elevation: 0,
      color: const Color(0xFFF7F9F8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: const Icon(Icons.alt_route_rounded, color: Color(0xFF006C3B)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
      ),
    );
  }
}
