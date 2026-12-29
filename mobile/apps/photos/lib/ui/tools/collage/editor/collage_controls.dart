import "dart:math" as math;

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/ui/tools/collage/editor/collage_layouts.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_scene.dart";
import "package:photos/ui/tools/collage/editor/collage_tiles.dart";

enum CollageRow { shape, layout, style }

enum CollageFramePart { outer, inner, corners, color }

const double collageControlsHeight = 164;

class CollageControls extends StatelessWidget {
  const CollageControls({
    required this.state,
    required this.row,
    required this.isFraming,
    required this.framePart,
    required this.onShapeButton,
    required this.onLayoutButton,
    required this.onStyleButton,
    required this.onText,
    required this.onAdd,
    required this.onShape,
    required this.onLayout,
    required this.onFlip,
    required this.onStyle,
    required this.onOpenFrame,
    required this.onCloseFrame,
    required this.onFramePart,
    required this.onFrameChanging,
    required this.onFrame,
    this.isWriting = false,
    this.hasStyles = true,
    super.key,
  });

  final CollageState state;
  final CollageRow row;
  final bool isFraming;
  final CollageFramePart framePart;

  final bool isWriting;
  final bool hasStyles;

  final VoidCallback onShapeButton;
  final VoidCallback onLayoutButton;
  final VoidCallback onStyleButton;
  final VoidCallback onText;

  final VoidCallback? onAdd;

  final ValueChanged<CollageShape> onShape;
  final ValueChanged<CollageLayout> onLayout;
  final ValueChanged<int> onFlip;
  final ValueChanged<CollageStyle> onStyle;

  final VoidCallback onOpenFrame;
  final VoidCallback onCloseFrame;
  final ValueChanged<CollageFramePart> onFramePart;

  final ValueChanged<CollageFrame> onFrameChanging;
  final ValueChanged<CollageFrame> onFrame;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: collageControlsHeight,
      child: _Swap(
        isSwapped: isFraming,
        first: Column(
          children: [
            const SizedBox(height: 2),
            SizedBox(
              height: 60,
              child: Visibility(
                visible: !isWriting,
                maintainState: true,
                child: _Choices(this),
              ),
            ),
            const SizedBox(height: 12),
            _RoundButtons(this),
          ],
        ),
        second: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: CollageFramePanel(
            frame: state.frame,
            part: framePart,
            hasSpacing: state.hasSpacing,
            hasColor: !state.style.isLook,
            onBack: onCloseFrame,
            onPart: onFramePart,
            onChanging: onFrameChanging,
            onChanged: onFrame,
          ),
        ),
      ),
    );
  }
}

class _Swap extends StatefulWidget {
  const _Swap({
    required this.isSwapped,
    required this.first,
    required this.second,
  });

  final bool isSwapped;
  final Widget first;
  final Widget second;

  @override
  State<_Swap> createState() => _SwapState();
}

class _SwapState extends State<_Swap> with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(
    vsync: this,
    duration: collageControlsMotion,
    value: widget.isSwapped ? 1 : 0,
  );
  late final CurvedAnimation _fade = CurvedAnimation(
    parent: _run,
    curve: Curves.easeOut,
    reverseCurve: Curves.easeOut.flipped,
  );
  late final CurvedAnimation _rise = CurvedAnimation(
    parent: _run,
    curve: collageControlsCurve,
    reverseCurve: collageControlsCurve.flipped,
  );

  @override
  void didUpdateWidget(_Swap old) {
    super.didUpdateWidget(old);
    if (widget.isSwapped == old.isSwapped) return;
    widget.isSwapped ? _run.forward() : _run.reverse();
  }

  @override
  void dispose() {
    _fade.dispose();
    _rise.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _run,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          Visibility(
            visible: !_run.isCompleted,
            maintainState: true,
            child: _side(
              isActive: !widget.isSwapped,
              opacity: 1 - _fade.value,
              child: widget.first,
            ),
          ),
          if (!_run.isDismissed)
            Transform.translate(
              offset: Offset(0, isStill ? 0 : 6 * (1 - _rise.value)),
              child: _side(
                isActive: widget.isSwapped,
                opacity: _fade.value,
                child: widget.second,
              ),
            ),
        ],
      ),
    );
  }

  Widget _side({
    required bool isActive,
    required double opacity,
    required Widget child,
  }) => IgnorePointer(
    ignoring: !isActive,
    child: ExcludeSemantics(
      excluding: !isActive,
      child: Opacity(opacity: opacity.clamp(0, 1), child: child),
    ),
  );
}

class _RoundButtons extends StatefulWidget {
  const _RoundButtons(this.controls);

  final CollageControls controls;

  @override
  State<_RoundButtons> createState() => _RoundButtonsState();
}

class _RoundButtonsState extends State<_RoundButtons> {
  final ScrollController _scroll = ScrollController();

  static const double _width = 84;
  static const double _pad = 12;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _slideIn(int index) {
    final at = index > 1 && !widget.controls.hasStyles ? index - 1 : index;
    _keepInView(
      context,
      _scroll,
      from: at * _width,
      to: (at + 1) * _width + 2 * _pad,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.strings;
    final c = widget.controls;
    final state = c.state;
    final shape = state.isStrip ? _stripLabel(state.ratio) : state.shape.label;
    Widget button(
      int index, {
      required String label,
      required VoidCallback? onTap,
      required Widget Function(Color) icon,
      String? semanticLabel,
      CollageRow? row,
    }) => SizedBox(
      width: _width,
      child: IgnorePointer(
        ignoring: onTap == null,
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: CollageRoundButton(
            label: label,
            semanticLabel: semanticLabel,
            icon: icon,
            isOn: row == c.row,
            isSelected: row == null ? null : row == c.row,
            onTap: onTap == null
                ? null
                : () {
                    _slideIn(index);
                    onTap();
                  },
          ),
        ),
      ),
    );
    return _SideScroll(
      controller: _scroll,
      pad: _pad,
      isCentered: true,
      children: [
        button(
          0,
          label: shape,
          semanticLabel: l10n.collageShape,
          row: CollageRow.shape,
          icon: (color) => CollageShapeIcon(state.ratio, color),
          onTap: c.onShapeButton,
        ),
        if (c.hasStyles)
          button(
            1,
            label: l10n.collageStyle,
            row: CollageRow.style,
            icon: collageHugeIcon(HugeIcons.strokeRoundedPaintBoard),
            onTap: c.onStyleButton,
          ),
        button(
          2,
          label: l10n.layout,
          row: CollageRow.layout,
          icon: collageHugeIcon(HugeIcons.strokeRoundedLayout04),
          onTap: c.onLayoutButton,
        ),
        button(
          3,
          label: l10n.imageEditorText,
          icon: collageHugeIcon(HugeIcons.strokeRoundedTextFont),
          onTap: c.onText,
        ),
        button(
          4,
          label: l10n.add,
          icon: collageHugeIcon(HugeIcons.strokeRoundedImageAdd02),
          onTap: c.onAdd,
        ),
      ],
    );
  }
}

String _stripLabel(double ratio) {
  final long = (ratio >= 1 ? ratio : 1 / ratio).toStringAsFixed(1);
  final short = long.endsWith(".0") ? long.substring(0, long.length - 2) : long;
  return ratio >= 1 ? "$short:1" : "1:$short";
}

class _SideScroll extends StatelessWidget {
  const _SideScroll({
    required this.controller,
    required this.pad,
    required this.children,
    this.isCentered = false,
  });

  final ScrollController controller;
  final double pad;
  final List<Widget> children;

  final bool isCentered;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      controller: controller,
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: math.max(0, box.maxWidth - 2 * pad),
        ),
        child: Row(
          mainAxisAlignment: isCentered
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: children,
        ),
      ),
    ),
  );
}

void _keepInView(
  BuildContext context,
  ScrollController scroll, {
  required double from,
  required double to,
}) {
  if (!scroll.hasClients || !scroll.position.hasContentDimensions) return;
  final position = scroll.position;
  final goal = _goal(
    position.pixels,
    position.viewportDimension,
    from: from,
    to: to,
  )?.clamp(position.minScrollExtent, position.maxScrollExtent);
  if (goal == null || goal == position.pixels) return;
  if (MediaQuery.disableAnimationsOf(context)) {
    scroll.jumpTo(goal);
  } else {
    scroll.animateTo(
      goal,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
    );
  }
}

double? _goal(
  double now,
  double view, {
  required double from,
  required double to,
}) => from < now
    ? from
    : to > now + view
    ? to - view
    : null;

class _Choice {
  const _Choice({
    required this.label,
    required this.mark,
    required this.onTap,
    this.size = const Size.square(collageTileSize),
  });

  final String label;
  final Widget Function(Color ink) mark;

  final VoidCallback? onTap;
  final Size size;
}

class _Choices extends StatefulWidget {
  const _Choices(this.controls);

  final CollageControls controls;

  @override
  State<_Choices> createState() => _ChoicesState();
}

class _ChoicesState extends State<_Choices>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: collageControlsMotion,
    value: 1,
  );
  late final Animation<double> _in = _enter.drive(
    CurveTween(curve: collageControlsCurve),
  );

  List<CollageLayout>? _layouts;
  List<(int, CollageLookPlan)>? _flips;

  @override
  void didUpdateWidget(_Choices old) {
    super.didUpdateWidget(old);
    if (!_hasSameChoices(old.controls.state, widget.controls.state)) {
      _layouts = null;
      _flips = null;
    }
    if (old.controls.row != widget.controls.row) _enter.forward(from: 0);
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  static bool _hasSameChoices(CollageState a, CollageState b) {
    if (a.style != b.style || a.shape != b.shape) return false;
    if (!identical(a.layout, b.layout)) return false;
    if (a.photos.length != b.photos.length) return false;
    for (var i = 0; i < a.photos.length; i++) {
      if (a.photos[i].shape != b.photos[i].shape) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.controls.row;
    final (:choices, :lit) = switch (row) {
      CollageRow.shape => _shapes(),
      CollageRow.layout =>
        widget.controls.state.style.isLook ? _flipTiles() : _layoutTiles(),
      CollageRow.style => _styles(),
    };
    final isStill = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _in,
      builder: (context, child) => Opacity(
        opacity: isStill ? 1 : _in.value,
        child: Transform.translate(
          offset: Offset(0, isStill ? 0 : 4 * (1 - _in.value)),
          child: child,
        ),
      ),
      child: _ChoiceRow(
        key: ValueKey(row),
        choices: choices,
        lit: lit,
        gap: row == CollageRow.shape ? 32 : 26,
        isCentered:
            row != CollageRow.layout || widget.controls.state.style.isLook,
      ),
    );
  }

  ({List<_Choice> choices, int lit}) _shapes() {
    final state = widget.controls.state;
    final lit = state.isStrip ? -1 : CollageShape.values.indexOf(state.shape);
    return (
      lit: lit,
      choices: [
        for (final (i, shape) in CollageShape.values.indexed)
          _Choice(
            label: shape.label,
            size: collageShapeTileSize(shape),
            mark: (ink) => CollageShapeMark(shape, ink),
            onTap: i == lit ? null : () => widget.controls.onShape(shape),
          ),
      ],
    );
  }

  ({List<_Choice> choices, int lit}) _layoutTiles() {
    final state = widget.controls.state;
    final name = context.strings.layout;
    final layouts = _layouts ??= collageArrangements(state);
    final lit = collageArrangementIndex(layouts, state.layout);
    return (
      lit: lit,
      choices: [
        for (final (i, layout) in layouts.indexed)
          _Choice(
            label: "$name ${i + 1}",
            mark: (ink) => i == lit
                ? CollageAdjustMark(ink)
                : CollageLayoutMark(layout, state.photos.length, ink),
            onTap: i == lit
                ? widget.controls.onOpenFrame
                : () => widget.controls.onLayout(layout),
          ),
      ],
    );
  }

  ({List<_Choice> choices, int lit}) _flipTiles() {
    final state = widget.controls.state;
    final name = context.strings.layout;
    final page = CollageFlipMark.pageFor(state.shape);
    final count = state.photos.length;
    final flips = _flips ??= [
      for (final flip in collageFlipsFor(state.style, count, state.shape))
        (flip, collageLookPlan(state.style, count, page, flip)),
    ];
    final lit = math.max(0, flips.indexWhere((f) => f.$1 == (state.flip & 3)));
    return (
      lit: lit,
      choices: [
        for (final (i, (flip, plan)) in flips.indexed)
          _Choice(
            label: "$name ${i + 1}",
            mark: (ink) => i == lit && state.style.hasFrame
                ? CollageAdjustMark(ink)
                : CollageFlipMark(plan, page, ink),
            onTap: i != lit
                ? () => widget.controls.onFlip(flip)
                : state.style.hasFrame
                ? widget.controls.onOpenFrame
                : null,
          ),
      ],
    );
  }

  ({List<_Choice> choices, int lit}) _styles() {
    final l10n = context.strings;
    final lit = CollageStyle.values.indexOf(widget.controls.state.style);
    return (
      lit: lit,
      choices: [
        for (final (i, style) in CollageStyle.values.indexed)
          _Choice(
            label: collageStyleName(l10n, style),
            mark: (ink) => CollageStyleMark(style, ink),
            onTap: i == lit ? null : () => widget.controls.onStyle(style),
          ),
      ],
    );
  }
}

class _ChoiceRow extends StatefulWidget {
  const _ChoiceRow({
    required this.choices,
    required this.lit,
    required this.gap,
    required this.isCentered,
    super.key,
  });

  final List<_Choice> choices;

  final int lit;
  final double gap;
  final bool isCentered;

  @override
  State<_ChoiceRow> createState() => _ChoiceRowState();
}

class _ChoiceRowState extends State<_ChoiceRow> {
  static const double _pad = 18;

  ScrollController? _scroll;

  double get _outerPad => _pad - widget.gap / 2;

  ({double from, double to})? get _litSpan {
    final lit = widget.lit;
    if (lit < 0 || lit >= widget.choices.length) return null;
    var from = 0.0;
    for (final c in widget.choices.take(lit)) {
      from += c.size.width + widget.gap;
    }
    return (from: from, to: from + widget.choices[lit].size.width + 2 * _pad);
  }

  double get _length => widget.choices.fold(
    2 * _pad - widget.gap,
    (sum, c) => sum + c.size.width + widget.gap,
  );

  @override
  void didUpdateWidget(_ChoiceRow old) {
    super.didUpdateWidget(old);
    if (old.lit == widget.lit && old.choices.length == widget.choices.length) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final span = _litSpan;
      final scroll = _scroll;
      if (!mounted || span == null || scroll == null) return;
      if (scroll.hasClients && _length > scroll.position.viewportDimension) {
        _keepInView(context, scroll, from: span.from, to: span.to);
      }
    });
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final span = _litSpan;
      final view = box.maxWidth;
      final scroll = _scroll ??= ScrollController(
        initialScrollOffset: span == null || _length <= view
            ? 0
            : _goal(0, view, from: span.from, to: span.to) ?? 0,
      );
      return _SideScroll(
        controller: scroll,
        pad: _outerPad,
        isCentered: widget.isCentered,
        children: [
          for (final (i, c) in widget.choices.indexed)
            CollageTap(
              label: c.label,
              isSelected: i == widget.lit,
              onTap: c.onTap,
              child: SizedBox(
                width: c.size.width + widget.gap,
                height: 60,
                child: Center(
                  child: CollageTile(
                    isLit: i == widget.lit,
                    size: c.size,
                    child: c.mark,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class CollageFramePanel extends StatelessWidget {
  const CollageFramePanel({
    required this.frame,
    required CollageFramePart part,
    required this.onBack,
    required this.onPart,
    required this.onChanging,
    required this.onChanged,
    this.hasSpacing = true,
    this.hasColor = true,
    super.key,
  }) : part =
           (part == CollageFramePart.inner && !hasSpacing) ||
               (part == CollageFramePart.color && !hasColor)
           ? CollageFramePart.outer
           : part;

  final CollageFrame frame;

  final CollageFramePart part;

  final bool hasSpacing;

  final bool hasColor;
  final VoidCallback onBack;
  final ValueChanged<CollageFramePart> onPart;

  final ValueChanged<CollageFrame> onChanging;
  final ValueChanged<CollageFrame> onChanged;

  static const double _edge = 24;

  @override
  Widget build(BuildContext context) {
    final l10n = context.strings;
    final parts = <(CollageFramePart, String, Widget Function(Color))>[
      (CollageFramePart.outer, l10n.collageFrameOuter, CollageOuterIcon.new),
      if (hasSpacing)
        (
          CollageFramePart.inner,
          l10n.collageFrameInner,
          collageHugeIcon(HugeIcons.strokeRoundedBorderInner),
        ),
      (
        CollageFramePart.corners,
        l10n.collageFrameCorners,
        collageHugeIcon(HugeIcons.strokeRoundedSquareRoundCorner),
      ),
      if (hasColor)
        (
          CollageFramePart.color,
          l10n.color,
          (_) => SizedBox.square(
            dimension: 24,
            child: CollageColorDot(frame.color),
          ),
        ),
    ];
    return Column(
      children: [
        SizedBox(
          height: 60,
          child: AnimatedSwitcher(
            duration: collageControlsMotion,
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeOut.flipped,
            child: KeyedSubtree(key: ValueKey(part), child: _control(l10n)),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final width = (box.maxWidth / 5).clamp(0.0, 72.0);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                SizedBox(
                  width: width,
                  child: CollageRoundButton(
                    label: l10n.back,
                    icon: collageHugeIcon(HugeIcons.strokeRoundedArrowLeft01),
                    onTap: onBack,
                  ),
                ),
                for (final (p, label, icon) in parts)
                  SizedBox(
                    width: width,
                    child: CollageRoundButton(
                      label: label,
                      icon: icon,
                      isOn: p == part,
                      isSelected: p == part,
                      onTap: () => onPart(p),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _control(StringsLocalizations l10n) => switch (part) {
    CollageFramePart.outer => _slider(
      l10n.collageFrameOuter,
      frame.outer,
      (v) => frame.copyWith(outer: v),
    ),
    CollageFramePart.inner => _slider(
      l10n.collageFrameInner,
      frame.inner,
      (v) => frame.copyWith(inner: v),
    ),
    CollageFramePart.corners => _slider(
      l10n.collageFrameCorners,
      frame.corners,
      (v) => frame.copyWith(corners: v),
    ),
    CollageFramePart.color => CollageSwatches(
      colors: collageColors,
      current: frame.color,
      edge: _edge,
      onColor: (color) => onChanged(frame.copyWith(color: color)),
    ),
  };

  Widget _slider(
    String label,
    double value,
    CollageFrame Function(double value) framed,
  ) => _FrameSlider(
    label: label,
    value: value,
    onChanging: (v) => onChanging(framed(v)),
    onChanged: (v) => onChanged(framed(v)),
  );
}

class _FrameSlider extends StatefulWidget {
  const _FrameSlider({
    required this.label,
    required this.value,
    required this.onChanging,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanging;
  final ValueChanged<double> onChanged;

  @override
  State<_FrameSlider> createState() => _FrameSliderState();
}

class _FrameSliderState extends State<_FrameSlider> {
  double? _moving;

  double get _value => _moving ?? widget.value.clamp(0, 100).roundToDouble();

  void _move(double raw) {
    final value = raw.roundToDouble();
    if (value == _value) return;
    setState(() => _moving = value);
    widget.onChanging(value);
  }

  void _letGo(double raw) {
    setState(() => _moving = null);
    widget.onChanged(raw.roundToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: CollageFramePanel._edge),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: widget.label,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: _FrameTrack.thickness,
                    trackShape: const _FrameTrack(),
                    thumbShape: _FrameThumb(colors.primary),
                    overlayShape: SliderComponentShape.noOverlay,
                    activeTrackColor: colors.primary,
                    inactiveTrackColor: collageTileColor(context),
                  ),
                  child: SizedBox(
                    height: 60,
                    child: Slider(
                      max: 100,
                      value: _value,
                      semanticFormatterCallback: (v) => "${v.round()}",
                      onChangeStart: (_) => widget.onChanging(_value),
                      onChanged: _move,
                      onChangeEnd: _letGo,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  "${_value.round()}",
                  style: TextStyles.body.copyWith(
                    color: colors.textLight,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const double _thumbRadius = 14;

class _FrameTrack extends SliderTrackShape {
  const _FrameTrack();

  static const double thickness = 24;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) => Rect.fromLTWH(
    offset.dx + _thumbRadius,
    offset.dy + (parentBox.size.height - thickness) / 2,
    (parentBox.size.width - 2 * _thumbRadius).clamp(0, double.infinity),
    thickness,
  );

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final travel = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final pill = Rect.fromLTRB(
      travel.left - _thumbRadius,
      travel.top,
      travel.right + _thumbRadius,
      travel.bottom,
    );
    final isFromLeft = textDirection == TextDirection.ltr;
    context.canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(pill, const Radius.circular(thickness / 2)),
      )
      ..drawRect(pill, Paint()..color = sliderTheme.inactiveTrackColor!)
      ..drawRect(
        Rect.fromLTRB(
          isFromLeft ? pill.left : thumbCenter.dx,
          pill.top,
          isFromLeft ? thumbCenter.dx : pill.right,
          pill.bottom,
        ),
        Paint()..color = sliderTheme.activeTrackColor!,
      )
      ..restore();
  }
}

class _FrameThumb extends SliderComponentShape {
  const _FrameThumb(this.color);

  final Color color;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.fromRadius(_thumbRadius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas
      ..drawCircle(
        center.translate(0, 1),
        _thumbRadius,
        Paint()
          ..color = const Color(0x40000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
      )
      ..drawCircle(center, _thumbRadius, Paint()..color = Colors.white)
      ..drawCircle(center, _thumbRadius - 2.5, Paint()..color = color);
  }
}

class CollagePhotoTools extends StatelessWidget {
  const CollagePhotoTools.photo({
    required this.onReplace,
    required this.onRemove,
    super.key,
  }) : onEdit = null,
       isWord = false;

  const CollagePhotoTools.word({
    required this.onEdit,
    required this.onRemove,
    super.key,
  }) : onReplace = null,
       isWord = true;

  final bool isWord;
  final VoidCallback? onEdit;
  final VoidCallback? onReplace;

  final VoidCallback? onRemove;

  static const Size size = Size(96, 44);

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    final l10n = context.strings;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () {},
      child: Container(
        width: size.width,
        height: size.height,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.xs),
        decoration: ShapeDecoration(
          color: colors.fillDarkest,
          shadows: Shadows.floating,
          shape: StadiumBorder(
            side: BorderSide(
              color: colors.strokeDark,
              strokeAlign: BorderSide.strokeAlignOutside,
            ),
          ),
        ),
        child: Row(
          children: [
            if (isWord)
              _ToolButton(
                label: l10n.edit,
                icon: HugeIcons.strokeRoundedPencilEdit02,
                onTap: onEdit,
              )
            else
              _ToolButton(
                label: l10n.collageReplace,
                icon: HugeIcons.strokeRoundedArrowLeftRight,
                onTap: onReplace,
              ),
            _ToolButton(
              label: l10n.remove,
              icon: HugeIcons.strokeRoundedDelete02,
              onTap: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatefulWidget {
  const _ToolButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final List<List<dynamic>> icon;

  final VoidCallback? onTap;

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _isDown = false;

  void _press(bool isDown) => setState(() => _isDown = isDown);

  @override
  Widget build(BuildContext context) {
    final color = context.componentColors.iconColor;
    final onTap = widget.onTap;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: widget.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        onTapDown: onTap == null ? null : (_) => _press(true),
        onTapUp: onTap == null ? null : (_) => _press(false),
        onTapCancel: onTap == null ? null : () => _press(false),
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: _isDown && onTap != null ? 0.08 : 0),
          ),
          child: Opacity(
            opacity: onTap == null ? 0.4 : 1,
            child: HugeIcon(icon: widget.icon, size: 20, color: color),
          ),
        ),
      ),
    );
  }
}
