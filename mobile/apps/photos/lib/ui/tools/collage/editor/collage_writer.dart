import "dart:math" as math;

import "package:ente_components/ente_components.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_tiles.dart";
import "package:photos/ui/tools/collage/editor/collage_words.dart";

const int collageMaxLetters = 120;

Future<CollageWord?> showCollageWriter(
  BuildContext context,
  CollageWord word,
) => Navigator.of(context).push<CollageWord>(_WriterRoute(word));

class _WriterRoute extends PageRouteBuilder<CollageWord> {
  _WriterRoute(CollageWord word)
    : super(
        opaque: false,
        transitionDuration: Motion.standard,
        reverseTransitionDuration: Motion.standard,
        pageBuilder: (_, _, _) => _WriterPage(word),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOut,
            reverseCurve: Curves.easeOut.flipped,
          ),
          child: child,
        ),
      );

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;
}

class _WriterPage extends StatefulWidget {
  const _WriterPage(this.word);

  final CollageWord word;

  @override
  State<_WriterPage> createState() => _WriterPageState();
}

class _WriterPageState extends State<_WriterPage> {
  late final TextEditingController _text = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.word.text,
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: widget.word.text.length,
      ),
    ),
  );
  late CollageWord _draft = widget.word;
  bool _isClosed = false;

  static const double _barHeight = 56;
  static const double _panelHeight = 136;

  static const double _lowPanelHeight = 56;

  static const double _lowPanelWidth = 608;

  static const double _leastField = 48;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _change(CollageWord draft) => setState(() => _draft = draft);

  void _close(CollageWord? result) {
    if (_isClosed) return;
    _isClosed = true;
    Navigator.of(context).pop(result);
  }

  void _done() => _close(_draft.copyWith(text: _text.text.trimRight()));

  @override
  Widget build(BuildContext context) {
    final l10n = context.strings;
    final colors = context.componentColors;
    final media = MediaQuery.of(context);
    final under = media.viewInsets.bottom + media.padding.bottom;
    final room = media.size.height - media.padding.top - under;
    final isLow = room - _barHeight - _panelHeight < 40;
    final hasLowPanel = room - _barHeight - _lowPanelHeight >= _leastField;
    final panelHeight = !isLow
        ? _panelHeight
        : hasLowPanel
        ? _lowPanelHeight
        : 0.0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: l10n.imageEditorText,
        child: Material(
          color: Colors.black.withValues(alpha: 0.72),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: media.padding.top + _barHeight,
                bottom: panelHeight + under,
                child: _field(l10n, isLow: isLow),
              ),
              Positioned(
                left: media.padding.left + 16,
                right: media.padding.right + 16,
                top: media.padding.top,
                height: _barHeight,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: _BarWord(
                        l10n.cancel,
                        color: Colors.white,
                        onTap: () => _close(null),
                      ),
                    ),
                    Flexible(
                      child: _BarWord(
                        l10n.done,
                        color: colors.primary,
                        onTap: _done,
                      ),
                    ),
                  ],
                ),
              ),
              if (panelHeight > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: panelHeight + under,
                  child: ColoredBox(
                    color: colors.backgroundBase,
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: media.padding.left,
                        right: media.padding.right,
                      ),
                      child: panelHeight == _lowPanelHeight
                          ? _lowPanel(l10n)
                          : _panel(l10n),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(StringsLocalizations l10n, {required bool isLow}) =>
      CustomSingleChildLayout(
        delegate: const _FieldPlace(),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _text,
          builder: (context, value, _) => _Field(
            text: _text,
            draft: _draft,
            hint: l10n.imageEditorEnterText,
            air: isLow ? 2 : 10,
          ),
        ),
      );

  Widget _panel(StringsLocalizations l10n) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: _fonts(l10n),
      ),
      SizedBox(height: 44, child: _colors(edge: 20)),
    ],
  );

  Widget _lowPanel(StringsLocalizations l10n) => Align(
    alignment: Alignment.topCenter,
    child: CollageSlideRow(
      least: _lowPanelWidth,
      builder: (_, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
        child: Row(
          children: [
            Expanded(child: _fonts(l10n)),
            Expanded(child: SizedBox(height: 44, child: _colors(edge: 12))),
          ],
        ),
      ),
    ),
  );

  Widget _fonts(StringsLocalizations l10n) => Row(
    children: [
      for (final font in CollageFont.values) ...[
        Expanded(
          child: _FontPill(
            font,
            isOn: font == _draft.font,
            onTap: () => _change(_draft.copyWith(font: font)),
          ),
        ),
        const SizedBox(width: 8),
      ],
      _FillButton(
        label: l10n.background,
        isOn: _draft.isFilled,
        onTap: () => _change(_draft.copyWith(isFilled: !_draft.isFilled)),
      ),
    ],
  );

  Widget _colors({required double edge}) => CollageSwatches(
    colors: collageColors,
    current: _draft.color,
    edge: edge,
    onColor: (color) => _change(_draft.copyWith(color: color)),
  );
}

class _BarWord extends StatelessWidget {
  const _BarWord(this.label, {required this.color, required this.onTap});

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => CollageTap(
    label: label,
    onTap: onTap,
    pressedScale: 1,
    child: Container(
      constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyles.large.copyWith(color: color),
          ),
        ),
      ),
    ),
  );
}

class _FieldPlace extends SingleChildLayoutDelegate {
  const _FieldPlace();

  static const double _top = 87;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (size.width - child.width) / 2,
    math.min(_top, math.max(0, (size.height - child.height) / 2)),
  );

  @override
  bool shouldRelayout(_FieldPlace old) => false;
}

class _Field extends StatelessWidget {
  const _Field({
    required this.text,
    required this.draft,
    required this.hint,
    required this.air,
  });

  final TextEditingController text;
  final CollageWord draft;
  final String hint;

  final double air;

  static const double _maxWidth = 326;
  static const double _side = 16;

  static const double _slack = 24;

  static const List<Shadow> _glow = [
    Shadow(color: Color(0xF2FFFFFF), blurRadius: 0.43),
    Shadow(color: Color(0x99FFFFFF), blurRadius: 3.46),
    Shadow(color: Color(0x8CFFFFFF), blurRadius: 13),
  ];

  TextStyle _style() {
    final isDark = collageInkOn(draft.color) == const Color(0xFFFFFFFF);
    return _letters(
      draft,
      34,
    ).copyWith(shadows: !draft.isFilled && isDark ? _glow : const []);
  }

  @override
  Widget build(BuildContext context) {
    final style = _style();
    final isEmpty = text.text.isEmpty;
    final direction = isEmpty
        ? Directionality.of(context)
        : collageReadingDirection(text.text);
    final words = TextPainter.computeWidth(
      text: TextSpan(text: isEmpty ? hint : text.text, style: style),
      textDirection: direction,
    );
    final most = math.min(
      _maxWidth,
      MediaQuery.sizeOf(context).width - 2 * _side,
    );
    final width = math.min(
      most,
      math.max(isEmpty ? 210.0 : 60.0, words + 2 * _side + _slack),
    );
    const none = OutlineInputBorder(borderSide: BorderSide.none);
    return MediaQuery.withNoTextScaling(
      child: Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: draft.isFilled ? draft.color : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: TextSelectionTheme(
          data: TextSelectionTheme.of(context).copyWith(
            selectionColor: draft.isFilled
                ? style.color!.withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.4),
          ),
          child: TextField(
            controller: text,
            autofocus: true,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [
              LengthLimitingTextInputFormatter(collageMaxLetters),
            ],
            onTapOutside: (_) {},
            textAlign: TextAlign.center,
            textDirection: direction,
            style: style,
            cursorColor: context.componentColors.primary,
            decoration: InputDecoration(
              isCollapsed: true,
              filled: false,
              contentPadding: EdgeInsets.symmetric(
                horizontal: _side,
                vertical: air,
              ),
              hintText: isEmpty ? hint : null,
              hintStyle: style.copyWith(
                color: style.color!.withValues(alpha: 0.45),
                shadows: const [],
              ),
              border: none,
              enabledBorder: none,
              focusedBorder: none,
            ),
          ),
        ),
      ),
    );
  }
}

String _family(CollageFont font) => switch (font) {
  CollageFont.inter => TextStyles.fontFamily,
  CollageFont.outfit => TextStyles.outfitFontFamily,
  CollageFont.gochiHand => "Gochi Hand",
};

TextStyle _letters(CollageWord word, double px) => collageWordStyle(
  word,
  px,
).copyWith(fontFamily: _family(word.font), package: TextStyles.fontPackage);

class _PanelBox extends StatelessWidget {
  const _PanelBox({required this.isOn, required this.child});

  final bool isOn;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    return AnimatedContainer(
      duration: collageControlsMotion,
      curve: Curves.easeOut,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.fillLight,
        borderRadius: BorderRadius.circular(22),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colors.primary.withValues(alpha: isOn ? 1 : 0),
          width: 2,
        ),
      ),
      child: child,
    );
  }
}

class _FontPill extends StatelessWidget {
  const _FontPill(this.font, {required this.isOn, required this.onTap});

  final CollageFont font;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = font == CollageFont.gochiHand ? "Gochi" : _family(font);
    return CollageTap(
      label: name,
      isSelected: isOn,
      pressedScale: 1,
      onTap: onTap,
      child: _PanelBox(
        isOn: isOn,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              name,
              maxLines: 1,
              style:
                  _letters(
                    CollageWord(
                      id: "",
                      text: name,
                      font: font,
                      color: context.componentColors.textBase,
                    ),
                    font == CollageFont.gochiHand ? 18 : 15,
                  ).copyWith(
                    fontWeight: font == CollageFont.inter
                        ? FontWeight.w400
                        : null,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FillButton extends StatelessWidget {
  const _FillButton({
    required this.label,
    required this.isOn,
    required this.onTap,
  });

  final String label;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    return CollageTap(
      label: label,
      isToggled: isOn,
      pressedScale: 1,
      onTap: onTap,
      child: SizedBox(
        width: 44,
        child: _PanelBox(
          isOn: isOn,
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isOn ? colors.textBase : null,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: colors.textBase, width: 1.5),
            ),
            child: Text(
              "A",
              textScaler: TextScaler.noScaling,
              style: TextStyles.bodyBold.copyWith(
                height: 1,
                color: isOn ? colors.backgroundBase : colors.textBase,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
