import 'package:flutter/material.dart';

class AtmosBadge extends StatelessWidget {
  final bool isAtmosSource;

  const AtmosBadge({
    super.key,
    required this.isAtmosSource,
  });

  @override
  Widget build(BuildContext context) {
    if (!isAtmosSource) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.white24,
        ),
      ),
      child: const Text(
        'DOLBY ATMOS SOURCE',
        style: TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}
