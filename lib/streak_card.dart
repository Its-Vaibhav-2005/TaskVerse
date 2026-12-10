import 'package:flutter/material.dart';
import 'model.dart';

const motivationQuotes = [
  'Small steps become lasting change.',
  'Showing up is a victory.',
  'One good choice at a time.',
  'Keep going. Your effort adds up.',
];

void celebrateCompletion(BuildContext context, int points) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 4),
      content: Row(
        children: [
          const Icon(Icons.celebration, color: Colors.amber),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Target reached! +$points VP\n${motivationQuotes[DateTime.now().day % motivationQuotes.length]}',
            ),
          ),
        ],
      ),
    ),
  );
}

class PriorityField extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const PriorityField({
    super.key,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: const InputDecoration(
      labelText: 'Priority',
      helperText: 'Priority edits apply tomorrow. Past rewards stay unchanged.',
      helperMaxLines: 2,
    ),
    items: const [
      DropdownMenuItem(value: 'high', child: Text('High · 30 VP')),
      DropdownMenuItem(value: 'medium', child: Text('Medium · 20 VP')),
      DropdownMenuItem(value: 'low', child: Text('Low · 10 VP')),
    ],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );
}

class StreakCard extends StatelessWidget {
  final List<Habit> habits;
  final DateTime now;
  final bool busy;
  final Future<void> Function(String) onRepair;
  const StreakCard({
    super.key,
    required this.habits,
    required this.now,
    required this.onRepair,
    this.busy = false,
  });
  @override
  Widget build(BuildContext context) {
    final best = habits.fold<int>(
      0,
      (n, h) => h.streak(now) > n ? h.streak(now) : n,
    );
    final repaired = habits.fold<int>(0, (n, h) => n + h.repairs.length);
    final next = nextRepairAt(habits);
    final available = next == null || !now.isBefore(next);
    final candidates = habits.where((h) => repairGap(h, now) != null).toList();
    final balance = vpBalance(habits);
    final accent = Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  color: accent,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Your streak',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Text(
                  '$balance VP',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '$best completed days in your best current streak',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '$repaired repaired gaps · repairs never count as completions',
            ),
            const SizedBox(height: 10),
            Text(
              motivationQuotes[now.day % motivationQuotes.length],
              style: TextStyle(color: accent),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed:
                  busy || !available || balance < 100 || candidates.isEmpty
                  ? null
                  : () async {
                      final id = await showDialog<String>(
                        context: context,
                        builder: (ctx) => SimpleDialog(
                          title: const Text('Repair one missed day'),
                          children: [
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24),
                              child: Text(
                                'Spend 100 VP. One repair per tracker every seven days. No completion or reward is added.',
                              ),
                            ),
                            ...candidates.map(
                              (h) => SimpleDialogOption(
                                onPressed: () => Navigator.pop(ctx, h.id),
                                child: Text(
                                  '${h.name} · ${dayKey(repairGap(h, now)!)}',
                                ),
                              ),
                            ),
                            SimpleDialogOption(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Cancel'),
                            ),
                          ],
                        ),
                      );
                      if (id != null) await onRepair(id);
                    },
              child: const Text('Repair streak · 100 VP'),
            ),
            Text(
              !available
                  ? 'Next repair: ${dayKey(next.toLocal())}'
                  : balance < 100
                  ? 'Earn 100 VP to repair a missed day.'
                  : candidates.isEmpty
                  ? 'No broken streak needs a repair.'
                  : 'One repair available · choose a habit above.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
