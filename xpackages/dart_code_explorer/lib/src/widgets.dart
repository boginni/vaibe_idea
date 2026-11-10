import 'package:flutter/material.dart';

Color roleColor(String role) => switch (role) {
      'repository' => Colors.indigo,
      'repository impl' => Colors.teal,
      'datasource' => Colors.deepPurple,
      'datasource impl' => Colors.purple,
      'dependency injection' => Colors.orange,
      _ => Colors.blueGrey,
    };

class RoleChip extends StatelessWidget {
  const RoleChip({super.key, required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    final color = roleColor(role);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(role, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

/// ✓ / ✗ step in the repository → impl → datasource → DI chain.
class StepChip extends StatelessWidget {
  const StepChip({super.key, required this.label, required this.ok, this.detail, this.onTap});

  final String label;
  final bool ok;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = ok ? Colors.green : Theme.of(context).colorScheme.error;
    return Tooltip(
      message: detail ?? '',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            border: Border.all(color: color.withValues(alpha: 0.5)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ok ? Icons.check : Icons.close, size: 14, color: color),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}
