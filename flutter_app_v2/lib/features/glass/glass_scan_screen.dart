import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/providers.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';
import 'glass_item_sheet.dart';
import 'glass_scan_match.dart';

/// The camera tab.
///
/// The scanning rules are the old ones — same controller settings, same
/// prefixes, same single latch so one detection cannot open two panels, and the
/// camera is stopped while the item panel is open and started again afterwards
/// even when that fails. What changed is the surface: a dark finder with glass
/// corners, and the fallback search underneath it for when the label is torn.
class GlassScanScreen extends ConsumerStatefulWidget {
  const GlassScanScreen({this.active = true, super.key});

  final bool active;

  @override
  ConsumerState<GlassScanScreen> createState() => _GlassScanScreenState();
}

class _GlassScanScreenState extends ConsumerState<GlassScanScreen>
    with SingleTickerProviderStateMixin {
  late final MobileScannerController _scanner = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  /// The line sweeping the frame. Only runs while this tab is the visible one,
  /// so a background tab is not repainting a camera at 60fps.
  late final AnimationController _beam = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  final TextEditingController _search = TextEditingController();
  bool _handling = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _start();
        _beam.repeat(reverse: true);
      });
    }
  }

  @override
  void didUpdateWidget(covariant GlassScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      _start();
      _beam.repeat(reverse: true);
    } else {
      _beam.stop();
      _scanner.stop();
    }
  }

  Future<void> _start() async {
    if (!mounted || !widget.active) return;
    try {
      await _scanner.start();
    } catch (_) {
      // The scanner widget shows its own permission state.
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _beam.dispose();
    _scanner.dispose();
    super.dispose();
  }

  void _say(String? message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = error;
    });
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling) return;
    final raw = capture.barcodes.isEmpty
        ? null
        : capture.barcodes.first.rawValue;
    if (raw == null || raw.isEmpty) return;
    _handling = true;

    final state = ref.read(inventoryProvider);
    final match = matchScannedCode(
      raw,
      chemicals: state.chemicals,
      apparatus: state.apparatus,
    );

    try {
      if (match == null) {
        _say('Not in your notebook', error: true);
        HapticFeedback.heavyImpact();
        await Future<void>.delayed(const Duration(seconds: 2));
        _say(null);
        return;
      }
      await _scanner.stop();
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      _say('Found ${match.name}');
      await showGlassItemSheet(context, item: match);
    } finally {
      // Always release the latch, or one failure kills the scanner for the rest
      // of the session.
      if (mounted) {
        _say(null);
        await _start();
      }
      _handling = false;
    }
  }

  List<ItemView> _results() {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return const <ItemView>[];
    final state = ref.watch(inventoryProvider);
    return [
      ...state.chemicals.map(ItemView.fromChemical),
      ...state.apparatus.map(ItemView.fromApparatus),
    ]
        .where(
          (item) =>
              '${item.name} ${item.subtitle} ${item.notes}'.toLowerCase().contains(
                query,
              ),
        )
        .take(6)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final state = ref.watch(inventoryProvider);
    final results = _results();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 118),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Scan',
                style: GlassType.pageTitle.copyWith(color: glass.text),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'point at a label',
                  style: GlassType.caption.copyWith(color: glass.textSoft),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AspectRatio(
          aspectRatio: .9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFF05070C)),
                if (widget.active)
                  MobileScanner(
                    controller: _scanner,
                    onDetect: _onDetect,
                    placeholderBuilder: (_) => const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                // corners
                for (final alignment in const [
                  Alignment.topLeft,
                  Alignment.topRight,
                  Alignment.bottomLeft,
                  Alignment.bottomRight,
                ])
                  Align(
                    alignment: alignment,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: _Corner(alignment: alignment),
                    ),
                  ),
                // sweeping line
                AnimatedBuilder(
                  animation: _beam,
                  builder: (context, child) => Align(
                    alignment: Alignment(0, -0.78 + _beam.value * 1.56),
                    child: child,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: .78,
                    child: Container(
                      height: 1.5,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            glass.blue.withValues(alpha: 0),
                            glass.blue.withValues(alpha: .9),
                            glass.blue.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: _RoundButton(
                    icon: Icons.flashlight_on_outlined,
                    onTap: _scanner.toggleTorch,
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      key: ValueKey<String?>('$_message$_messageIsError'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: _messageIsError
                            ? glass.red.withValues(alpha: .82)
                            : Colors.black.withValues(alpha: .55),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: .16),
                          width: .5,
                        ),
                      ),
                      child: Text(
                        _message ?? 'Hold the label inside the frame',
                        textAlign: TextAlign.center,
                        style: GlassType.caption.copyWith(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'OR SEARCH',
            style: GlassType.section.copyWith(color: glass.textSoft),
          ),
        ),
        const SizedBox(height: 8),
        GlassPanel(
          radius: GlassRadius.row,
          blur: 20,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          child: Row(
            children: [
              Icon(Icons.search, size: 17, color: glass.textSoft),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  cursorColor: glass.blue,
                  style: GlassType.rowTitle.copyWith(
                    color: glass.text,
                    fontSize: 15,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    hintText: 'Name or formula',
                    hintStyle: GlassType.body.copyWith(color: glass.textDim),
                  ),
                ),
              ),
              if (_search.text.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    _search.clear();
                    setState(() {});
                  },
                  child: Icon(Icons.cancel, size: 16, color: glass.textDim),
                ),
            ],
          ),
        ),
        if (results.isEmpty && _search.text.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          GlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
            child: Column(
              children: [
                Text(
                  'Nothing matches',
                  style: GlassType.rowTitle.copyWith(color: glass.text),
                ),
                const SizedBox(height: 4),
                Text(
                  'Try a formula, or scan the label instead',
                  style: GlassType.caption.copyWith(color: glass.textDim),
                ),
              ],
            ),
          ),
        ],
        if (results.isNotEmpty) ...[
          const SizedBox(height: 10),
          GlassPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < results.length; i++)
                  _ResultRow(
                    item: results[i],
                    divider: i < results.length - 1,
                    onTap: () =>
                        showGlassItemSheet(context, item: results[i]),
                  ),
              ],
            ),
          ),
        ],
        if (_search.text.trim().isEmpty) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              state.chemicals.isEmpty && state.apparatus.isEmpty
                  ? 'Nothing on the shelf yet'
                  : 'A label you cannot read is usually a bottle you cannot '
                        'find — searching the name works too.',
              textAlign: TextAlign.center,
              style: GlassType.caption.copyWith(
                color: glass.textDim,
                fontSize: 11,
                height: 1.5,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One corner of the finder. The two edges fade out, which reads as a frame
/// rather than four boxes.
class _Corner extends StatelessWidget {
  const _Corner({required this.alignment});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final top = alignment.y < 0;
    final left = alignment.x < 0;
    final side = BorderSide(
      color: Colors.white.withValues(alpha: .9),
      width: 2.5,
      style: BorderStyle.solid,
    );
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        border: Border(
          top: top ? side : BorderSide.none,
          bottom: top ? BorderSide.none : side,
          left: left ? side : BorderSide.none,
          right: left ? BorderSide.none : side,
        ),
        borderRadius: BorderRadius.only(
          topLeft: top && left ? const Radius.circular(8) : Radius.zero,
          topRight: top && !left ? const Radius.circular(8) : Radius.zero,
          bottomLeft: !top && left ? const Radius.circular(8) : Radius.zero,
          bottomRight: !top && !left ? const Radius.circular(8) : Radius.zero,
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .45),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: .2),
            width: .5,
          ),
        ),
        child: Icon(icon, size: 18, color: Colors.white),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.item,
    required this.divider,
    required this.onTap,
  });

  final ItemView item;
  final bool divider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        decoration: BoxDecoration(
          border: divider
              ? Border(bottom: BorderSide(color: glass.hairline, width: .5))
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: glass.hairline, width: .5),
              ),
              child: Text(
                item.isChemical ? 'R' : 'A',
                style: GlassType.mono.copyWith(
                  color: glass.textSoft,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassType.rowTitle.copyWith(
                      color: glass.text,
                      fontSize: 14.5,
                    ),
                  ),
                  if (item.subtitle.isNotEmpty)
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassType.caption.copyWith(
                        color: glass.textSoft,
                        fontSize: 11.5,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${formatQuantity(item.quantity)} ${item.unit}',
              style: GlassType.numeral.copyWith(
                color: glass.text,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
