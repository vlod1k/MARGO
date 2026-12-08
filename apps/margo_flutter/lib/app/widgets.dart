import 'package:flutter/material.dart';

import 'theme.dart';

class EditorialDock extends StatelessWidget {
  const EditorialDock({
    super.key,
    required this.labels,
    required this.icons,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final List<IconData> icons;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final compact = MediaQuery.sizeOf(context).height <= 520;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);
    final active = dark ? const Color(0xffffe4a1) : const Color(0xff644915);
    final inactive = dark ? const Color(0xffcad7d5) : const Color(0xff38524a);
    final radius = BorderRadius.circular(100);
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(12, 5, 12, 10),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            color: dark ? const Color(0xff26333a) : const Color(0xffe2ebe1),
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(
                color: dark ? const Color(0xff5f7679) : const Color(0xff7f968a),
              ),
            ),
            elevation: 2,
            shadowColor: dark
                ? const Color(0x470b1817)
                : const Color(0x28253d30),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, size) {
                final itemWidth = size.maxWidth / labels.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: duration,
                      curve: const Cubic(.2, .75, .33, 1),
                      left: selected * itemWidth,
                      width: itemWidth,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: CustomPaint(painter: _DockLight(dark)),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < labels.length; i++)
                          Expanded(
                            child: Semantics(
                              selected: i == selected,
                              child: InkWell(
                                onTap: () => onSelect(i),
                                splashFactory: duration == Duration.zero
                                    ? NoSplash.splashFactory
                                    : null,
                                hoverColor: dark
                                    ? const Color(0x18eaf7ec)
                                    : const Color(0xffcfdcd0),
                                focusColor: active.withValues(alpha: .18),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: compact ? 48 : 64,
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      2,
                                      compact ? 7 : 12,
                                      2,
                                      5,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          icons[i],
                                          size: compact ? 15 : 19,
                                          color: i == selected
                                              ? active
                                              : inactive,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          labels[i],
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                fontSize: 11.5,
                                                letterSpacing: 0,
                                                color: i == selected
                                                    ? active
                                                    : inactive,
                                                fontWeight: i == selected
                                                    ? FontWeight.w800
                                                    : FontWeight.w600,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DockLight extends CustomPainter {
  const _DockLight(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(6, 5, size.width - 12, size.height - 10),
        Radius.circular((size.height - 10) / 2),
      ),
      Paint()..color = dark ? const Color(0x24ffe8aa) : const Color(0x2edca944),
    );
  }

  @override
  bool shouldRepaint(_DockLight oldDelegate) => oldDelegate.dark != dark;
}

class Brand extends StatelessWidget {
  final bool compact, inverse;
  const Brand({super.key, this.compact = false, this.inverse = false});
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 37,
          height: 49,
          child: CustomPaint(painter: CrownPainter()),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MARGO',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: compact ? 26 : 32,
                letterSpacing: 1.8,
                color: inverse
                    ? ivory
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
            if (!compact)
              Text(
                'Каждый день — открытие',
                style: TextStyle(
                  color: inverse
                      ? sand
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class CrownPainter extends CustomPainter {
  const CrownPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 45, size.height / 55);
    final p = Paint()
      ..color = brandGold
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.6;
    final path = Path()
      ..moveTo(7, 17)
      ..lineTo(15, 25)
      ..lineTo(22.5, 10)
      ..lineTo(30, 25)
      ..lineTo(38, 17)
      ..lineTo(34, 37)
      ..lineTo(11, 37)
      ..close();
    canvas.drawPath(path, p);
    canvas.drawLine(const Offset(11, 42), const Offset(34, 42), p);
    canvas.drawCircle(const Offset(22.5, 5), 2, p);
    canvas.drawCircle(const Offset(22.5, 32), 1.5, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class MechanismPhoto extends StatelessWidget {
  const MechanismPhoto({super.key});

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/articles/antikythera-fragments.jpg',
    width: double.infinity,
    fit: BoxFit.contain,
    semanticLabel:
        'Три бронзовых фрагмента антикитерского механизма в музейной витрине',
    frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
      opacity: frame == null ? 0 : 1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      child: frame == null ? const FigurePlaceholder() : child,
    ),
    errorBuilder: (context, error, stack) =>
        const FigurePlaceholder(label: 'Изображение недоступно'),
  );
}

/// Quiet state for a figure that is still decoding or failed to load.
class FigurePlaceholder extends StatelessWidget {
  const FigurePlaceholder({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? const Color(0xff2b4248) : const Color(0xffd4e1d9),
      child: label == null
          ? const SizedBox.shrink()
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  label!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: dark
                        ? const Color(0xffcad7d5)
                        : const Color(0xff33514a),
                  ),
                ),
              ),
            ),
    );
  }
}

class PageHeading extends StatelessWidget {
  final String eyebrow, title, description;
  const PageHeading({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.description,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
        const SizedBox(height: 13),
        Text(title, style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 9),
        Text(
          description,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

Future<void> runUi(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }
}
