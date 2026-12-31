import 'package:flutter/material.dart';

import '../../../core/motion.dart';
import '../../../core/theme/chalk_theme.dart';
import '../../inventory/domain/models.dart';
import '../domain/monthly_report.dart';

/// The month's heaviest draws, written as liquid.
///
/// The bar answers "how much of what was here", which is why a 5 g item and a
/// 500 mL item can share one chart: lengths are shares, not amounts. The number
/// beside each bar carries the amount and its unit.
///
/// Bars grow one after another (55 ms apart, 400 ms each) so the chart reads in
/// rank order rather than arriving all at once. `easeOutBack` is not used here
/// on purpose — an overshooting width would push the fill past the end of its
/// own track, which looks like a bug rather than a flourish.
class UsageBars extends StatefulWidget {
  const UsageBars({required this.bars, this.title = 'MOST USED', super.key});

  final List<UsageBar> bars;
  final String title;

  /// One bar's own travel, in milliseconds.
  static const travel = 400;

  /// How long each bar waits behind the one before it.
  static const stagger = 55;

  @override
  State<UsageBars> createState() => _UsageBarsState();
}

class _UsageBarsState extends State<UsageBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _totalMs),
  );

  bool _started = false;

  int get _totalMs =>
      UsageBars.travel + UsageBars.stagger * (widget.bars.length - 1).clamp(0, 99);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (LabMotion.reduced(context)) {
      _controller.value = 1;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// How far bar [index] has grown, 0–1, given the shared clock.
  double _progress(int index) {
    final elapsed = _controller.value * _totalMs;
    final local = (elapsed - index * UsageBars.stagger) / UsageBars.travel;
    return LabMotion.enterCurve.transform(local.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.title,
          style: ChalkType.written(
            context.chalk,
            size: ChalkType.small,
            color: context.chalk.chalkDim,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Share of each item’s supply used this month.',
          style: ChalkType.written(
            context.chalk,
            size: ChalkType.small,
            color: context.chalk.chalkDim,
          ),
        ),
        const SizedBox(height: 12),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Column(
            children: [
              for (var i = 0; i < widget.bars.length; i++)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: i == widget.bars.length - 1 ? 0 : 12,
                  ),
                  child: _Bar(bar: widget.bars[i], progress: _progress(i)),
                ),
            ],
          ),
        ),
        // No trailing rule here: the card already closes below its content,
        // and a divider under the last bar drew an orphan hairline at the
        // bottom edge of the "MOST USED" card.
        const SizedBox(height: 4),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.bar, required this.progress});

  final UsageBar bar;

  /// 0–1: how much of its share this bar has grown so far.
  final double progress;

  @override
  Widget build(BuildContext context) {
    final chalk = context.chalk;
    final row = bar.row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                row.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ChalkType.written(chalk, size: ChalkType.small),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${formatQuantity(bar.amount)} ${bar.unit}',
              style: ChalkType.written(
                chalk,
                size: ChalkType.body,
                weight: FontWeight.w700,
              ),
            ),
            // minWidth keeps the column aligned at 1x, but lets the
            // percentage grow instead of clipping when the user scales text.
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 38),
              child: Text(
                '${(bar.share * 100).round()}%',
                textAlign: TextAlign.right,
                style: ChalkType.written(
                  chalk,
                  size: ChalkType.micro,
                  color: chalk.chalkDim,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Container(
          height: 7,
          decoration: BoxDecoration(
            color: chalk.hairline.withValues(alpha: .8),
            borderRadius: BorderRadius.circular(4),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: (bar.share * progress).clamp(0.0, 1.0),
            child: DecoratedBox(
              key: ValueKey<String>('usage-fill-${row.id}'),
              decoration: BoxDecoration(
                color: chalk.green,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
