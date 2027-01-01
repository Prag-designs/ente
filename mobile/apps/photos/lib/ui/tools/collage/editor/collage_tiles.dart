import "dart:math" as math;

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/foundation.dart" show listEquals;
import "package:material_ui/material_ui.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_scene.dart";

const Duration collageControlsMotion = Duration(milliseconds: 160);

const Curve collageControlsCurve = Cubic(0.23, 1, 0.32, 1);

const double collageTileSize = 44;
const double _tileRadius = 9;

const double _ringReach = 4;

Color collageTileColor(BuildContext context) {
  final colors = context.componentColors;
  return Theme.of(context).brightness == Brightness.dark
      ? colors.fillDarkest
      : colors.fillLight;
}

class CollageTap extends StatefulWidget {
  const CollageTap({
    required this.label,
    required this.onTap,
    required this.child,
    this.value,
    this.isSelected,
    this.isToggled,
    this.pressedScale = 0.97,
    super.key,
  });

  final String label;
  final String? value;
  final bool? isSelected;
  final bool? isToggled;

  final VoidCallback? onTap;
  final double pressedScale;
  final Widget child;

  @override
  State<CollageTap> createState() => _CollageTapState();
}

class _CollageTapState extends State<CollageTap> {
  bool _isDown = false;

  void _press(bool isDown) => setState(() => _isDown = isDown);

  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: widget.isSelected,
      toggled: widget.isToggled,
      label: widget.label,
      value: widget.value,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: _isDown && !isStill ? widget.pressedScale : 1,
          duration: collageControlsMotion,
          curve: collageControlsCurve,
          child: widget.child,
        ),
      ),
    );
  }
}

class CollageRoundButton extends StatelessWidget {
  const CollageRoundButton({
    required this.label,
    required this.onTap,
    required this.icon,
    this.semanticLabel,
    this.isOn = false,
    this.isSelected,
    super.key,
  });

  final String label;

  final String? semanticLabel;

  final VoidCallback? onTap;
  final bool isOn;

  final bool? isSelected;

  final Widget Function(Color color) icon;

  static const double height = 90;
  static const double _circle = 60;

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return CollageTap(
      label: semanticLabel ?? label,
      value: semanticLabel == null ? null : label,
      isSelected: isSelected,
      pressedScale: 1,
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            AnimatedContainer(
              duration: collageControlsMotion,
              curve: Curves.easeOut,
              width: _circle,
              height: _circle,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOn
                    ? colors.fillBase.withValues(alpha: isDark ? 0.18 : 0.12)
                    : colors.fillLight,
              ),
              child: icon(isOn ? colors.textBase : colors.iconColor),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyles.body.copyWith(color: colors.textBase),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget Function(Color) collageHugeIcon(List<List<dynamic>> icon) =>
    (color) => HugeIcon(icon: icon, color: color);

class CollageShapeIcon extends StatelessWidget {
  const CollageShapeIcon(this.ratio, this.color, {super.key});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const long = 20.0;
    final r = ratio.clamp(0.3, 3.4);
    final box = Rect.fromCenter(
      center: const Offset(12, 12),
      width: r >= 1 ? long : long * r,
      height: r >= 1 ? long / r : long,
    );
    return CustomPaint(
      size: const Size.square(24),
      painter: _BoxesPainter(
        [_rounded(box.deflate(0.75), 3)],
        color,
        line: 1.5,
      ),
    );
  }
}

class CollageOuterIcon extends StatelessWidget {
  const CollageOuterIcon(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(24),
    painter: _BoxesPainter(
      [
        _rounded(const Rect.fromLTRB(2.75, 2.75, 21.25, 21.25), 4),
        _rounded(const Rect.fromLTRB(7.25, 7.25, 16.75, 16.75), 1.5),
      ],
      color,
      line: 1.5,
    ),
  );
}

RRect _rounded(Rect box, double radius) => RRect.fromRectAndRadius(
  box,
  Radius.circular(math.min(radius, box.shortestSide / 2)),
);

class CollageTile extends StatelessWidget {
  const CollageTile({
    required this.isLit,
    required this.child,
    this.size = const Size.square(collageTileSize),
    super.key,
  });

  final bool isLit;
  final Size size;

  final Widget Function(Color ink) child;

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size.width,
          height: size.height,
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: collageTileColor(context),
            borderRadius: BorderRadius.circular(_tileRadius),
          ),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: isLit ? colors.textBase : colors.textLight),
            duration: collageControlsMotion,
            curve: Curves.easeOut,
            builder: (context, ink, _) => child(ink!),
          ),
        ),
        Positioned(
          left: -_ringReach,
          top: -_ringReach,
          right: -_ringReach,
          bottom: -_ringReach,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: collageControlsMotion,
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_tileRadius + _ringReach),
                border: Border.all(
                  color: colors.primary.withValues(alpha: isLit ? 1 : 0),
                  width: 2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Size collageShapeTileSize(CollageShape shape) {
  final r = shape.ratio;
  final h = r >= 1
      ? 40.0
      : r >= 0.7
      ? 44.0
      : 48.0;
  return Size(math.max(32, (h * r).roundToDouble()), h);
}

class CollageShapeMark extends StatelessWidget {
  const CollageShapeMark(this.shape, this.ink, {super.key});

  final CollageShape shape;
  final Color ink;

  @override
  Widget build(BuildContext context) => Text(
    shape.label,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.visible,
    textScaler: TextScaler.noScaling,
    style: TextStyles.mini.copyWith(
      color: ink,
      fontSize: 11,
      height: 12 / 11,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
  );
}

class CollageAdjustMark extends StatelessWidget {
  const CollageAdjustMark(this.ink, {super.key});

  final Color ink;

  @override
  Widget build(BuildContext context) =>
      HugeIcon(icon: HugeIcons.strokeRoundedSlidersHorizontal, color: ink);
}

const double _markSize = 30;

class CollageLayoutMark extends StatelessWidget {
  const CollageLayoutMark(this.layout, this.count, this.ink, {super.key});

  final CollageLayout layout;

  final int count;
  final Color ink;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(_markSize),
    painter: _BoxesPainter([
      for (final box in layout.isStrip ? _strip() : _cells())
        _rounded(box, layout.isStrip ? 1.2 : 1.5),
    ], ink),
  );

  List<Rect> _cells() {
    const gap = 2.2;
    return [
      for (final c in layout.cells)
        Rect.fromLTWH(
          c.left * _markSize + gap / 2,
          c.top * _markSize + gap / 2,
          math.max(1, c.width * _markSize - gap),
          math.max(1, c.height * _markSize - gap),
        ),
    ];
  }

  List<Rect> _strip() {
    const gap = 1.8;
    final side = math.min(11.0, (_markSize - (count - 1) * gap) / count);
    final from = (_markSize - count * side - (count - 1) * gap) / 2;
    final middle = (_markSize - side) / 2;
    final isAcross = layout.id == CollageLayout.stripAcross;
    return [
      for (var i = 0; i < count; i++)
        Rect.fromLTWH(
          isAcross ? from + i * (side + gap) : middle,
          isAcross ? middle : from + i * (side + gap),
          side,
          side,
        ),
    ];
  }
}

class _BoxesPainter extends CustomPainter {
  _BoxesPainter(this.boxes, this.color, {this.line});

  final List<RRect> boxes;
  final Color color;
  final double? line;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (line != null) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = line!;
    }
    for (final box in boxes) {
      canvas.drawRRect(box, paint);
    }
  }

  @override
  bool shouldRepaint(_BoxesPainter old) =>
      !listEquals(old.boxes, boxes) || old.color != color;
}

const double _drawingWidth = 200;

class CollageFlipMark extends StatelessWidget {
  const CollageFlipMark(this.plan, this.page, this.ink, {super.key});

  final CollageLookPlan plan;

  final Size page;
  final Color ink;

  static Size pageFor(CollageShape shape) =>
      Size(_drawingWidth, _drawingWidth / shape.ratio.clamp(0.72, 1));

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(_markSize),
    painter: _FlipPainter(plan, page, ink),
  );
}

class _FlipPainter extends CustomPainter {
  _FlipPainter(this.plan, this.page, this.ink);

  final CollageLookPlan plan;
  final Size page;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / math.max(page.width, page.height);
    canvas.translate(
      (size.width - page.width * k) / 2,
      (size.height - page.height * k) / 2,
    );
    for (final cell in plan.cells) {
      if (cell.isPage) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Offset.zero & (page * k),
            const Radius.circular(2),
          ),
          Paint()..color = ink.withValues(alpha: ink.a * 0.38),
        );
      } else {
        _drawPrint(canvas, cell, k, spread: -0.5, minCorner: 0.8, color: ink);
      }
    }
  }

  @override
  bool shouldRepaint(_FlipPainter old) =>
      old.plan != plan || old.page != page || old.ink != ink;
}

void _drawPrint(
  Canvas canvas,
  CollageCell cell,
  double k, {
  required Color color,
  double spread = 0,
  double minCorner = 0,
  bool isStamp = false,
}) {
  final center = cell.rect.center * k;
  final box = Rect.fromCenter(
    center: Offset.zero,
    width: cell.rect.width * k + 2 * spread,
    height: cell.rect.height * k + 2 * spread,
  );
  if (box.isEmpty) return;
  final paint = Paint()..color = color;
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..rotate(cell.angle * math.pi / 180);
  if (isStamp) {
    final paper = collageStampPath(
      box,
      across: (box.width / 3).round(),
      down: (box.height / 3).round(),
      hole: 0.85,
    );
    canvas.drawPath(paper, paint);
  } else {
    final r = cell.mat == CollageMat.round
        ? cell.rect.width * k / 2 + spread
        : math.max(minCorner, math.min(cell.corners.topLeft.x, 12) * k);
    canvas.drawRRect(_rounded(box, r), paint);
  }
  canvas.restore();
}

const double _toothStart = 0.78;
const double _toothHole = 8.6;

Path collageStampPath(
  Rect rect, {
  required int across,
  required int down,
  required double hole,
}) {
  final nx = math.max(2, across);
  final ny = math.max(2, down);
  var seed = (nx * 37 + ny * 101) * 97;
  double uneven() {
    seed = (seed * 16807 + 11) % 2147483647;
    return (seed / 2147483647 - 0.5) * hole / _toothHole;
  }

  final path = Path()..moveTo(rect.left, rect.top);
  void side(Offset from, Offset to, int holes, double turn) {
    final length = (to - from).distance;
    final along = Offset.fromDirection(turn);
    final start = length / holes * _toothStart;
    for (var i = 0; i < holes; i++) {
      final at =
          start + i * (length - 2 * start) / (holes - 1) + uneven() * 0.8;
      final radius = math.max(0.0, hole + uneven() * 0.7);
      path.arcTo(
        Rect.fromCircle(center: from + along * at, radius: radius),
        turn + math.pi,
        -math.pi,
        false,
      );
    }
    path.lineTo(to.dx, to.dy);
  }

  side(rect.topLeft, rect.topRight, nx, 0);
  side(rect.topRight, rect.bottomRight, ny, math.pi / 2);
  side(rect.bottomRight, rect.bottomLeft, nx, math.pi);
  side(rect.bottomLeft, rect.topLeft, ny, -math.pi / 2);
  return path..close();
}

const List<Color> _photoGreys = [
  Color(0xFF8F8F8F),
  Color(0xFFA9A9A9),
  Color(0xFF7D7D7D),
  Color(0xFF9C9C9C),
];

String collageStyleName(StringsLocalizations l10n, CollageStyle style) =>
    switch (style) {
      CollageStyle.none => l10n.collageStyleNone,
      CollageStyle.torn => l10n.collageStyleTorn,
      CollageStyle.stamps => l10n.collageStyleStamps,
      CollageStyle.magnets => l10n.collageStyleMagnets,
      CollageStyle.grain => l10n.collageStyleGrain,
    };

class CollageStyleMark extends StatelessWidget {
  const CollageStyleMark(this.style, this.ink, {super.key});

  final CollageStyle style;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    if (style == CollageStyle.none) {
      return CustomPaint(
        size: const Size.square(_markSize),
        painter: _BoxesPainter([
          for (final box in _four) _rounded(box, 1.5),
        ], ink),
      );
    }
    return SizedBox.square(
      dimension: collageTileSize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (style == CollageStyle.torn)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF6FA6A8),
                    Color(0xFF6FA6A8),
                    Color(0xFF3C7F7D),
                    Color(0xFF3C7F7D),
                  ],
                  stops: [0, 0.62, 0.62, 1],
                ),
              ),
            )
          else
            ColoredBox(color: style.frame.color),
          CustomPaint(painter: _LookPainter(_tilePlanOf(style))),
        ],
      ),
    );
  }

  static const List<Rect> _four = [
    Rect.fromLTWH(0, 0, 13.5, 13.5),
    Rect.fromLTWH(16.5, 0, 13.5, 13.5),
    Rect.fromLTWH(0, 16.5, 13.5, 13.5),
    Rect.fromLTWH(16.5, 16.5, 13.5, 13.5),
  ];
}

final Map<CollageStyle, CollageLookPlan> _tilePlans = {};

CollageLookPlan _tilePlanOf(CollageStyle style) => _tilePlans.putIfAbsent(
  style,
  () => collageLookPlan(style, 4, const Size.square(_drawingWidth), 0),
);

class _LookPainter extends CustomPainter {
  _LookPainter(this.plan);

  final CollageLookPlan plan;

  static const List<Color> _bars = [
    Color(0xFFDFD95C),
    Color(0xFFAD8A43),
    Color(0xFFF1954F),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / _drawingWidth;
    for (var i = 0; i < plan.cells.length; i++) {
      final cell = plan.cells[i];
      if (cell.isPage) continue;
      if (cell.mat == CollageMat.stamp) {
        _drawPrint(
          canvas,
          cell,
          k,
          spread: 1.7,
          isStamp: true,
          color: Colors.white,
        );
      } else if (cell.matPad > 0) {
        _drawPrint(canvas, cell, k, spread: 9 * k, color: Colors.white);
      }
      _drawPrint(canvas, cell, k, color: _photoGreys[i % _photoGreys.length]);
    }
    for (final m in plan.magnets) {
      canvas.drawCircle(
        m.rect.center * k,
        m.rect.width * k * 0.62,
        Paint()..color = m.color,
      );
    }
    final bars = plan.bars;
    if (bars != null) {
      for (final (i, color) in _bars.indexed) {
        canvas.drawRect(
          Rect.fromLTWH(
            bars.left * k,
            (bars.top + i * bars.height * 0.36) * k,
            bars.width * k,
            bars.height * 0.28 * k,
          ),
          Paint()..color = color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LookPainter old) => old.plan != plan;
}

class CollageSwatches extends StatelessWidget {
  const CollageSwatches({
    required this.colors,
    required this.current,
    required this.edge,
    required this.onColor,
    super.key,
  });

  final List<Color> colors;
  final Color current;

  final double edge;
  final ValueChanged<Color> onColor;

  static const double _dot = 26;

  @override
  Widget build(BuildContext context) {
    final name = context.strings.color;
    return CollageSlideRow(
      least: 2 * edge + _dot + (_dot + _ringReach) * (colors.length - 1),
      builder: (context, width) {
        final step = colors.length < 2
            ? _dot
            : (width - 2 * edge - _dot) / (colors.length - 1);
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: math.max(0, edge + _dot / 2 - step / 2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, color) in colors.indexed)
                Expanded(
                  child: CollageTap(
                    label: "$name ${i + 1}",
                    isSelected: color == current,
                    pressedScale: 0.94,
                    onTap: color == current ? null : () => onColor(color),
                    child: Center(
                      child: _Swatch(color, isLit: color == current),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class CollageSlideRow extends StatelessWidget {
  const CollageSlideRow({
    required this.least,
    required this.builder,
    super.key,
  });

  final double least;
  final Widget Function(BuildContext context, double width) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth >= least
        ? builder(context, box.maxWidth)
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: least, child: builder(context, least)),
          ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color, {required this.isLit});

  final Color color;
  final bool isLit;

  @override
  Widget build(BuildContext context) => OverflowBox(
    maxWidth: double.infinity,
    maxHeight: double.infinity,
    child: AnimatedContainer(
      duration: collageControlsMotion,
      curve: Curves.easeOut,
      width: CollageSwatches._dot + 2 * _ringReach,
      height: CollageSwatches._dot + 2 * _ringReach,
      padding: const EdgeInsets.all(_ringReach - 2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: context.componentColors.textBase.withValues(
            alpha: isLit ? 1 : 0,
          ),
          width: 2,
        ),
      ),
      child: CollageColorDot(color, edgeOpacity: 0.4),
    ),
  );
}

class CollageColorDot extends StatelessWidget {
  const CollageColorDot(this.color, {this.edgeOpacity = 0.5, super.key});

  final Color color;
  final double edgeOpacity;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(
        color: const Color(0xFF808080).withValues(alpha: edgeOpacity),
      ),
    ),
  );
}
