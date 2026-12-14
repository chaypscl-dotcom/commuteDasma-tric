import 'package:flutter/material.dart';
import '../models/transit_models.dart';

class RouteResultCard extends StatelessWidget {
  final CommuteOption option;
  final bool isSelected;
  final VoidCallback onSelect;

  const RouteResultCard({
    super.key,
    required this.option,
    this.isSelected = false,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    // Find main jeepney segment to get placard / route name
    final jeepSegment = option.segments.firstWhere(
      (s) => s.mode == TransitMode.jeepney,
      orElse: () => option.segments.first,
    );

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFE8F5E9) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected
              ? const Color(0xFF1B8043)
              : _getCategoryColor(option.category).withValues(alpha: 0.5),
          width: isSelected ? 2.5 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildCategoryBadge(option.category),
              Text(
                '₱${option.totalFare.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1B8043),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Show Jeepney Name/Signboard (Placard)
          if (jeepSegment.mode == TransitMode.jeepney)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amber.shade100,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amber.shade700, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.directions_bus, size: 18, color: Colors.black87),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Ride: ${jeepSegment.fromName.replaceAll("Board: ", "")}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            '${option.totalTimeMin.toStringAsFixed(0)} min',
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ...option.segments.expand((segment) => [
                _buildModeIcon(segment.mode),
                if (option.segments.last != segment)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(Icons.arrow_forward, size: 14, color: Colors.grey),
                  ),
              ]),
              const Spacer(),
              ElevatedButton(
                onPressed: onSelect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: isSelected
                      ? const Color(0xFF1B8043)
                      : _getCategoryColor(option.category),
                  foregroundColor: Colors.white,
                  elevation: isSelected ? 3 : 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(isSelected ? 'Selected' : 'Select Route'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '${option.transferCount} transfer${option.transferCount == 1 ? '' : 's'}',
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text('•', style: TextStyle(color: Colors.grey)),
              ),
              const Text(
                'Walking included',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }


  Widget _buildCategoryBadge(String category) {
    final color = _getCategoryColor(category);
    IconData icon;
    switch (category) {
      case 'Recommended': icon = Icons.star; break;
      case 'Cheapest': icon = Icons.arrow_downward; break;
      case 'Fastest': icon = Icons.bolt; break;
      default: icon = Icons.info;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            category,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeIcon(TransitMode mode) {
    IconData icon;
    String label;
    switch (mode) {
      case TransitMode.walk: icon = Icons.directions_walk; label = 'Walk'; break;
      case TransitMode.jeepney: icon = Icons.directions_bus; label = 'Jeepney'; break;
      case TransitMode.tricycle: icon = Icons.electric_rickshaw; label = 'Tricycle'; break;
      case TransitMode.bus: icon = Icons.directions_bus_filled; label = 'Bus'; break;
      case TransitMode.uvExpress: icon = Icons.airport_shuttle; label = 'UV'; break;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 24, color: Colors.black87),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }

  Color _getCategoryColor(String category) {
    switch (category) {
      case 'Recommended': return Colors.green;
      case 'Cheapest': return Colors.blue;
      case 'Fastest': return Colors.orange;
      case 'Fewest Transfers': return Colors.purple;
      default: return Colors.grey;
    }
  }
}
