// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Flat, separated rows keep transaction lists compact and scannable.
class TrackListRow extends StatelessWidget {
  const TrackListRow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [child, const Divider(height: 1)],
  );
}

class TrackEmptyState extends StatelessWidget {
  const TrackEmptyState({
    super.key,
    required this.title,
    required this.description,
    this.action,
  });

  final String title, description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

class TrackReportSummary extends StatelessWidget {
  const TrackReportSummary({
    super.key,
    required this.sales,
    required this.expenses,
    required this.profit,
  });

  final String sales, expenses, profit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Profit', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            profit,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: colors.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          _AmountLine(label: 'Sales', amount: sales),
          const SizedBox(height: 8),
          _AmountLine(label: 'Expenses', amount: expenses),
        ],
      ),
    );
  }
}

class _AmountLine extends StatelessWidget {
  const _AmountLine({required this.label, required this.amount});
  final String label, amount;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          amount,
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    ],
  );
}
