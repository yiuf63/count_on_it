import 'package:flutter/material.dart';

class ClarificationCard extends StatelessWidget {
  final String userNote;
  final List<String> questions;
  final List<List<String>> options;
  final Function(int questionIndex, int optionIndex) onOptionSelected;

  const ClarificationCard({
    super.key,
    required this.userNote,
    required this.questions,
    required this.options,
    required this.onOptionSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text('需要确认', style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '"$userNote"',
              style: TextStyle(
                color: Theme.of(context).colorScheme.outline,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < questions.length; i++) ...[
              Text(
                questions[i],
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(
                  options[i].length,
                  (j) => OutlinedButton(
                    onPressed: () => onOptionSelected(i, j),
                    child: Text(options[i][j]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
