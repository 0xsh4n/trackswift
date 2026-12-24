// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brand_mark.dart';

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

class TrackSectionHeader extends StatelessWidget {
  const TrackSectionHeader(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class TrackErrorNotice extends StatelessWidget {
  const TrackErrorNotice(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: colors.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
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

class TrackMenuItem {
  const TrackMenuItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.group,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String? group;
}

class TrackNavDrawer extends StatelessWidget {
  const TrackNavDrawer({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelect,
    this.subtitle,
  });

  final List<TrackMenuItem> items;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selectedIndex = items.indexWhere((i) => i.id == selectedId);
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Row(
          children: [
            const BrandMark(size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('TrackSwift', style: theme.textTheme.titleMedium),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 20),
        child: Divider(height: 1),
      ),
      const SizedBox(height: 8),
    ];

    String? lastGroup;
    for (final item in items) {
      if (item.group != null && item.group != lastGroup) {
        if (lastGroup != null) {
          children.add(
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Divider(height: 1),
            ),
          );
        }
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 20, 6),
            child: Text(
              item.group!,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
        lastGroup = item.group;
      }
      children.add(
        NavigationDrawerDestination(
          icon: Icon(item.icon),
          selectedIcon: Icon(item.selectedIcon),
          label: Text(item.label),
        ),
      );
    }

    return NavigationDrawer(
      selectedIndex: selectedIndex >= 0 ? selectedIndex : null,
      onDestinationSelected: (index) {
        Navigator.pop(context);
        onSelect(items[index].id);
      },
      children: children,
    );
  }
}

Future<void> showTrackMenuSheet({
  required BuildContext context,
  required List<TrackMenuItem> items,
  required String selectedId,
  required ValueChanged<String> onSelect,
  String? badge,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final colors = theme.colorScheme;
      final rows = <Widget>[];
      String? lastGroup;
      for (final item in items) {
        if (item.group != null && item.group != lastGroup) {
          if (lastGroup != null) rows.add(const SizedBox(height: 6));
          rows.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Text(
                item.group!,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
          lastGroup = item.group;
        }
        rows.add(
          _MenuSheetTile(
            item: item,
            selected: item.id == selectedId,
            onTap: () {
              Navigator.pop(sheetContext);
              onSelect(item.id);
            },
          ),
        );
      }
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: Row(
                  children: [
                    const BrandMark(size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Menu', style: theme.textTheme.titleMedium),
                    ),
                    if (badge != null && badge.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(9999),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Text(
                          badge,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Divider(height: 1),
              ),
              const SizedBox(height: 8),
              ...rows,
            ],
          ),
        ),
      );
    },
  );
}

class _MenuSheetTile extends StatelessWidget {
  const _MenuSheetTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final TrackMenuItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 20,
                  color: selected
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    item.label,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.check, size: 18, color: colors.onPrimaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
