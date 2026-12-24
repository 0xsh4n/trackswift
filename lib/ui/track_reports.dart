// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import 'track_surfaces.dart';

enum ReportPeriod {
  day('Day'),
  month('Month'),
  quarter('Quarter'),
  year('Year'),
  custom('Custom');

  const ReportPeriod(this.label);
  final String label;
}

({String from, String to}) computePeriodRange(
  ReportPeriod period,
  String todayIso,
) {
  final now = DateTime.parse('${todayIso}T00:00:00Z');
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  return switch (period) {
    ReportPeriod.day => (from: todayIso, to: todayIso),
    ReportPeriod.month => (
      from: iso(DateTime.utc(now.year, now.month, 1)),
      to: todayIso,
    ),
    ReportPeriod.quarter => (
      from: iso(DateTime.utc(now.year, ((now.month - 1) ~/ 3) * 3 + 1, 1)),
      to: todayIso,
    ),
    ReportPeriod.year => (from: '${now.year}-01-01', to: todayIso),
    ReportPeriod.custom => (from: todayIso, to: todayIso),
  };
}

class ReportExportOptions {
  const ReportExportOptions({
    required this.pdf,
    required this.includePnl,
    required this.includePayments,
    required this.includeTopItems,
    required this.includeDaily,
    required this.includeHours,
    required this.title,
  });

  final bool pdf;
  final bool includePnl;
  final bool includePayments;
  final bool includeTopItems;
  final bool includeDaily;
  final bool includeHours;
  final String title;
}

Future<ReportExportOptions?> showReportExportSheet(
  BuildContext context, {
  required bool initialPdf,
  bool hasHours = false,
  String defaultTitle = '',
}) {
  return showModalBottomSheet<ReportExportOptions>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _ReportExportSheet(
      initialPdf: initialPdf,
      hasHours: hasHours,
      defaultTitle: defaultTitle,
    ),
  );
}

class _ReportExportSheet extends StatefulWidget {
  const _ReportExportSheet({
    required this.initialPdf,
    required this.hasHours,
    required this.defaultTitle,
  });

  final bool initialPdf;
  final bool hasHours;
  final String defaultTitle;

  @override
  State<_ReportExportSheet> createState() => _ReportExportSheetState();
}

class _ReportExportSheetState extends State<_ReportExportSheet> {
  late bool pdf = widget.initialPdf;
  bool includePnl = true;
  bool includePayments = true;
  bool includeTopItems = true;
  bool includeDaily = true;
  bool includeHours = true;
  late final titleController = TextEditingController(text: widget.defaultTitle);

  @override
  void dispose() {
    titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Export settings', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Choose the format and sections to include.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.picture_as_pdf_outlined),
                    label: Text('PDF'),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.table_chart_outlined),
                    label: Text('CSV'),
                  ),
                ],
                selected: {pdf},
                onSelectionChanged: (v) => setState(() => pdf = v.first),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Report label (optional)',
                  hintText: 'e.g. Q4 Profit & Loss',
                ),
              ),
              const SizedBox(height: 12),
              const TrackSectionHeader('Sections'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Profit & Loss summary'),
                value: includePnl,
                onChanged: (v) => setState(() => includePnl = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Payment split'),
                value: includePayments,
                onChanged: (v) => setState(() => includePayments = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Top items'),
                value: includeTopItems,
                onChanged: (v) => setState(() => includeTopItems = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Daily sales breakdown'),
                value: includeDaily,
                onChanged: (v) => setState(() => includeDaily = v),
              ),
              if (widget.hasHours)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Busiest hours'),
                  value: includeHours,
                  onChanged: (v) => setState(() => includeHours = v),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(
                  context,
                  ReportExportOptions(
                    pdf: pdf,
                    includePnl: includePnl,
                    includePayments: includePayments,
                    includeTopItems: includeTopItems,
                    includeDaily: includeDaily,
                    includeHours: widget.hasHours && includeHours,
                    title: titleController.text.trim(),
                  ),
                ),
                icon: Icon(pdf ? Icons.picture_as_pdf : Icons.table_chart),
                label: Text(pdf ? 'Share PDF' : 'Share CSV'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TrackPnlCard extends StatelessWidget {
  const TrackPnlCard({
    super.key,
    required this.salesMinor,
    required this.expensesMinor,
    required this.formatMoney,
    this.grossMinor,
  });

  final int salesMinor;
  final int expensesMinor;
  final int? grossMinor;
  final String Function(int minor) formatMoney;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profit = salesMinor - expensesMinor;
    final marginPct = salesMinor <= 0 ? 0.0 : (profit * 100.0) / salesMinor;
    final expenseRatio = salesMinor <= 0
        ? (expensesMinor > 0 ? 1.0 : 0.0)
        : (expensesMinor / salesMinor).clamp(0.0, 1.0);
    final profitColor = profit >= 0 ? colors.primary : colors.error;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Profit & Loss',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: profit >= 0
                      ? colors.primaryContainer
                      : colors.errorContainer,
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: Text(
                  '${marginPct.toStringAsFixed(1)}% margin',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: profit >= 0
                        ? colors.onPrimaryContainer
                        : colors.onErrorContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            formatMoney(profit),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: profitColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(9999),
            child: SizedBox(
              height: 8,
              child: LinearProgressIndicator(
                value: salesMinor <= 0 && expensesMinor <= 0
                    ? 0
                    : 1.0 - expenseRatio,
                backgroundColor: colors.errorContainer,
                color: colors.primary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Net margin',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                'Expenses ${(expenseRatio * 100).toStringAsFixed(0)}% of revenue',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          _PnlRow(label: 'Revenue (Sales)', amount: formatMoney(salesMinor)),
          const SizedBox(height: 8),
          _PnlRow(
            label: 'Operating Expenses',
            amount: formatMoney(expensesMinor),
          ),
          if (grossMinor != null) ...[
            const SizedBox(height: 8),
            _PnlRow(label: 'Gross Profit', amount: formatMoney(grossMinor!)),
          ],
        ],
      ),
    );
  }
}

class _PnlRow extends StatelessWidget {
  const _PnlRow({required this.label, required this.amount});
  final String label, amount;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 12),
      Text(
        amount,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    ],
  );
}

class TrackDailyPoint {
  const TrackDailyPoint(this.day, this.total);
  final String day;
  final int total;
}

class TrackSalesChart extends StatelessWidget {
  const TrackSalesChart({
    super.key,
    required this.points,
    required this.formatMoney,
  });

  final List<TrackDailyPoint> points;
  final String Function(int minor) formatMoney;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final visible = points.length > 31
        ? points.sublist(points.length - 31)
        : points;

    if (visible.isEmpty) {
      return const TrackEmptyState(
        title: 'No chart data',
        description: 'Daily sales bars appear once sales are recorded.',
      );
    }

    final maxVal = visible.fold<int>(1, (m, p) => p.total > m ? p.total : m);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 180,
            child: BarChart(
              BarChartData(
                maxY: maxVal.toDouble(),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: maxVal / 3,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => colors.surfaceContainerHighest,
                    getTooltipItem: (group, _, rod, _) {
                      final p = visible[group.x];
                      return BarTooltipItem(
                        '${p.day}\n${formatMoney(p.total)}',
                        theme.textTheme.labelMedium!.copyWith(
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 24,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= visible.length) {
                          return const SizedBox.shrink();
                        }
                        final show =
                            idx == 0 ||
                            idx == visible.length - 1 ||
                            (visible.length > 4 && idx == visible.length ~/ 2);
                        if (!show) return const SizedBox.shrink();
                        final label = visible[idx].day.length >= 10
                            ? visible[idx].day.substring(5)
                            : visible[idx].day;
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            label,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < visible.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: visible[i].total.toDouble(),
                          width: visible.length > 16 ? 7 : 12,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                          color: colors.primary,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          if (points.length > 31) ...[
            const SizedBox(height: 8),
            Text(
              'Showing the last 31 days with sales.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class TrackShareRow extends StatelessWidget {
  const TrackShareRow({
    super.key,
    required this.label,
    required this.amountText,
    required this.share,
    this.subtitle,
  });

  final String label;
  final String amountText;
  final double share;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pct = (share.clamp(0.0, 1.0) * 100).toStringAsFixed(0);
    return TrackListRow(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$pct%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  amountText,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(9999),
              child: LinearProgressIndicator(
                minHeight: 5,
                value: share.clamp(0.0, 1.0),
                backgroundColor: colors.surfaceContainer,
                color: colors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
