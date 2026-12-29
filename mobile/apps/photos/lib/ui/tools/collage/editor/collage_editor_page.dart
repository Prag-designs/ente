import "dart:async";
import "dart:math" as math;

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/foundation.dart";
import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/ui/tools/collage/editor/collage_canvas.dart";
import "package:photos/ui/tools/collage/editor/collage_controls.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_layouts.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_rive.dart";
import "package:photos/ui/tools/collage/editor/collage_scene.dart";
import "package:photos/ui/tools/collage/editor/collage_words.dart";
import "package:photos/ui/tools/collage/editor/collage_writer.dart";

class CollageEditorPage extends StatefulWidget {
  const CollageEditorPage({
    required this.photoKeys,
    required this.source,
    this.onSave,
    this.onPickPhotos,
    this.onConfirmDiscard,
    this.onChanged,
    this.initialState,
    this.initialRow = CollageRow.shape,
    super.key,
  });

  final List<Object> photoKeys;
  final CollagePhotoSource source;

  final Future<void> Function(CollageState state)? onSave;

  final Future<List<Object>> Function(int most)? onPickPhotos;

  final Future<bool> Function(BuildContext context)? onConfirmDiscard;

  final ValueChanged<CollageState>? onChanged;

  final CollageState? initialState;

  final CollageRow initialRow;

  @override
  State<CollageEditorPage> createState() => _CollageEditorPageState();
}

const Key _saveKey = ValueKey("save");

Widget _topWordTransition(Widget word, Animation<double> fade) {
  return FadeTransition(
    opacity: fade,
    child: AnimatedBuilder(
      animation: fade,
      builder: (context, child) => IgnorePointer(
        ignoring: switch (fade.status) {
          AnimationStatus.completed => false,
          AnimationStatus.forward => word.key == _saveKey,
          AnimationStatus.reverse || AnimationStatus.dismissed => true,
        },
        child: child,
      ),
      child: word,
    ),
  );
}

class _CollageEditorPageState extends State<CollageEditorPage> {
  late final List<CollageState> _history = [
    widget.initialState ?? _firstState(),
  ];
  int _index = 0;

  final ValueNotifier<CollageState?> _live = ValueNotifier(null);

  CollageState? _onCanvas;

  late CollageRow _row = widget.initialRow;

  bool _isFraming = false;
  CollageFramePart _framePart = CollageFramePart.outer;

  bool _isSliding = false;

  Object? _selected;
  String? _pickedWord;

  bool _isCarrying = false;

  Timer? _toolsSettling;

  bool _askingToLeave = false;
  bool _isWriting = false;

  Timer? _writerLeaving;

  int _slider = 0;

  int _steps = 0;

  bool _picking = false;

  Size _room = Size.zero;

  CollageState get _state => _live.value ?? _history[_index];
  bool get _canUndo => _index > 0;
  bool get _canRedo => _index < _history.length - 1;

  Size _sizeOf(CollageState state) => collageFitCanvas(_room, state.ratio);

  CollagePhoto _fresh(Object key) =>
      CollagePhoto(key, aspect: widget.source.aspectOf(key));

  CollageState _firstState() {
    const shape = CollageShape.square;
    return collageTidy(
      CollageState(
        photos: [for (final k in widget.photoKeys) _fresh(k)],
        layout: collageLayoutsFor(widget.photoKeys.length, shape).first,
        shape: shape,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    CollageRive.load().then((_) {
      if (mounted) setState(() {});
    }).ignore();
  }

  @override
  void dispose() {
    _live.dispose();
    _toolsSettling?.cancel();
    _writerLeaving?.cancel();
    super.dispose();
  }

  void _commit(
    CollageState changed, {
    CollageState Function(CollageState kept)? stillMoving,
  }) {
    final next = collageApart(collageTidy(changed), _history[_index]);
    setState(() {
      if (stillMoving == null) {
        if (_isSliding) _slider++;
        _isSliding = false;
      }
      _live.value = stillMoving?.call(next);
      _history.removeRange(_index + 1, _history.length);
      _history.add(next);
      _index++;
      _dropStaleSelection();
    });
    widget.onChanged?.call(next);
  }

  void _step(int by) {
    if (by < 0 ? !_canUndo : !_canRedo) return;
    setState(() {
      _live.value = null;
      _steps++;
      if (_isSliding) _slider++;
      _isSliding = false;
      _index += by;
      if (!_history[_index].style.hasFrame) _isFraming = false;
      _dropStaleSelection();
    });
    widget.onChanged?.call(_history[_index]);
  }

  void _dropStaleSelection() {
    final state = _history[_index];
    if (state.photos.every((p) => p.key != _selected)) _selected = null;
    _pickedWord = _wordOf(state, _pickedWord)?.id;
  }

  CollageWord? _wordOf(CollageState state, String? id) =>
      state.words.where((word) => word.id == id).firstOrNull;

  void _settle() {
    final live = _live.value;
    if (live == null) return;
    final kept = _history[_index];
    CollageState framed(CollageState state) =>
        state.copyWith(frame: live.frame);
    if (!_isTouched(live)) {
      _live.value = _isSliding ? framed(kept) : null;
    } else if (_isSliding) {
      _commit(live.copyWith(frame: kept.frame), stillMoving: framed);
    } else {
      _commit(live);
    }
  }

  void _touched(CollageState next) {
    final onCanvas = _onCanvas;
    if (onCanvas != null && !collageSameButFrame(_state, onCanvas)) return;
    _live.value = _state.copyWith(photos: next.photos, words: next.words);
    _onCanvas = _live.value;
  }

  bool _isTouched(CollageState live) =>
      !listEquals(_places(live), _places(_history[_index]));

  List<Object> _places(CollageState state) => [
    for (final w in state.words)
      (w.id, w.center, w.size, w.angle, w.isFreeAcross, w.isFreeDown),
    for (final p in state.photos) (p.key, p.focus, p.zoom, p.turns),
  ];

  void _learnAspect(Object key, Size picture) {
    if (picture.isEmpty || !picture.isFinite) return;
    final aspect = picture.width / picture.height;
    bool isNews(CollagePhoto photo) {
      final known = photo.aspect;
      return photo.key == key &&
          (known == null || (known / aspect - 1).abs() > 0.02);
    }

    CollageState corrected(CollageState state) => state.photos.any(isNews)
        ? collageTidy(
            state.copyWith(
              photos: [
                for (final photo in state.photos)
                  isNews(photo) ? photo.copyWith(aspect: aspect) : photo,
              ],
            ),
          )
        : state;

    if (!_history.any((state) => state.photos.any(isNews))) return;
    setState(() {
      final live = _live.value;
      for (var i = 0; i < _history.length; i++) {
        _history[i] = corrected(_history[i]);
      }
      if (live != null) _live.value = corrected(live);
    });
    _settle();
  }

  void _setShape(CollageShape shape) {
    HapticFeedback.selectionClick();
    final state = _state;
    if (shape == state.shape && !state.isStrip) return;
    _commit(
      state.copyWith(
        shape: shape,
        layout: state.isStrip
            ? collageLayoutsFor(state.photos.length, shape).first
            : null,
      ),
    );
  }

  void _nextShape() {
    final state = _state;
    const shapes = CollageShape.values;
    _setShape(
      state.isStrip
          ? state.shape
          : shapes[(state.shape.index + 1) % shapes.length],
    );
    setState(() => _row = CollageRow.shape);
  }

  void _nextLayout() {
    final state = _state;
    HapticFeedback.selectionClick();
    if (state.style.isLook) {
      final flips = collageFlipsFor(
        state.style,
        state.photos.length,
        state.shape,
      );
      if (flips.length > 1) {
        final at = flips.indexOf(state.flip);
        _commit(state.copyWith(flip: flips[(at + 1) % flips.length]));
      }
    } else {
      final layouts = collageArrangements(state);
      final at = collageArrangementIndex(layouts, state.layout);
      final next = layouts[(at + 1) % layouts.length];
      if (next.id != state.layout.id) _commit(state.copyWith(layout: next));
    }
    setState(() => _row = CollageRow.layout);
  }

  void _setStyle(CollageStyle style) {
    HapticFeedback.selectionClick();
    final state = _state;
    if (style == state.style) return;
    _letGo();
    _isFraming = false;
    final next = state.copyWith(
      style: style,
      flip: 0,
      frame: style.frame,
      layout: style.isLook && state.layout.isStrip
          ? collageLayoutsFor(state.photos.length, state.shape).first
          : null,
    );
    _commit(style.isLook ? next.copyWith(photos: collageSeated(next)) : next);
  }

  void _nextStyle() {
    const styles = CollageStyle.values;
    _setStyle(styles[(_state.style.index + 1) % styles.length]);
    setState(() => _row = CollageRow.style);
  }

  void _letGo() {
    _selected = null;
    _pickedWord = null;
  }

  void _tapPhoto(Object key) => setState(() {
    final again = _selected == key;
    _letGo();
    if (!again) _selected = key;
    _quietTools();
  });

  void _tapWord(String id, {required bool again}) {
    if (again) {
      _write(id);
      return;
    }
    setState(() {
      _letGo();
      _pickedWord = id;
      _quietTools();
    });
  }

  void _quietTools() {
    _toolsSettling?.cancel();
    _toolsSettling = Timer(const Duration(milliseconds: 300), () {});
  }

  VoidCallback _steady(VoidCallback act) => () {
    if (!(_toolsSettling?.isActive ?? false)) act();
  };

  Future<void> _write(String? id) async {
    if (_isWriting) return;
    _endSlide();
    final opened = _state;
    final old = _wordOf(opened, id);
    if (id != null && old == null) return;
    _isWriting = true;
    setState(() {
      _letGo();
      _isFraming = false;
    });
    final CollageWord? written;
    try {
      written = await showCollageWriter(
        context,
        old ?? const CollageWord(id: "", text: "", isFilled: true),
      );
    } finally {
      _isWriting = false;
      if (mounted) {
        _writerLeaving = Timer(const Duration(milliseconds: 300), () {
          if (mounted) setState(() => _writerLeaving = null);
        });
        setState(() {});
      }
    }
    if (written == null || !mounted) return;
    final state = _state;
    if (old == null) {
      if (written.text.trim().isEmpty) return;
      final (next, added) = collageAddWord(state, written);
      _commit(next);
      setState(() => _pickedWord = added);
      return;
    }
    if (_wordOf(state, old.id) == null) return;
    if (written.text.trim().isEmpty) {
      _removeWord(old.id);
      return;
    }
    setState(() => _pickedWord = old.id);
    if (written.text == old.text &&
        written.font == old.font &&
        written.color == old.color &&
        written.isFilled == old.isFilled) {
      return;
    }
    _commit(collageRewriteWord(state, written));
  }

  void _removeWord(String id) {
    final state = _state;
    if (_wordOf(state, id) == null) return;
    _pickedWord = null;
    _commit(collageRemoveWord(state, id));
  }

  void _slideFrame(CollageFrame frame) {
    if (!_isSliding) setState(() => _isSliding = true);
    _live.value = _state.copyWith(frame: frame);
  }

  void _setFrame(CollageFrame frame) {
    final kept = _history[_index];
    final live = _live.value;
    final isHeld =
        live != null &&
        !(identical(live.photos, kept.photos) &&
            identical(live.words, kept.words));
    final touched = isHeld ? live : null;
    setState(() => _isSliding = false);
    if (frame.isSameAs(kept.frame)) {
      _live.value = touched?.copyWith(frame: frame);
    } else {
      _commit(
        kept.copyWith(frame: frame),
        stillMoving: touched == null
            ? null
            : (kept) => touched.copyWith(frame: kept.frame),
      );
    }
  }

  void _endSlide() {
    if (_isSliding) _setFrame(_state.frame);
  }

  Future<List<Object>> _pick(int most) async {
    final pick = widget.onPickPhotos;
    if (pick == null || _picking || most <= 0) return const [];
    _picking = true;
    try {
      final keys = await pick(most);
      if (!mounted) return const [];
      final inside = {for (final photo in _state.photos) photo.key};
      return [
        for (final key in keys)
          if (inside.add(key)) key,
      ];
    } finally {
      _picking = false;
    }
  }

  int get _roomLeft => collageMaxPhotos - _state.photos.length;

  Future<void> _addPhotos() async {
    final keys = (await _pick(_roomLeft)).take(math.max(0, _roomLeft));
    if (keys.isEmpty) return;
    _commit(
      _state.copyWith(
        photos: [..._state.photos, for (final k in keys) _fresh(k)],
      ),
    );
  }

  Future<void> _replaceSelected() async {
    final old = _selected;
    if (old == null) return;
    final key = (await _pick(1)).firstOrNull;
    if (key == null) return;
    final at = _state.photos.indexWhere((p) => p.key == old);
    if (at < 0) return;
    _selected = key;
    _commit(_state.copyWith(photos: [..._state.photos]..[at] = _fresh(key)));
  }

  void _removeSelected() {
    final photos = _state.photos;
    final at = photos.indexWhere((p) => p.key == _selected);
    if (at < 0 || photos.length <= collageMinPhotos) return;
    _commit(_state.copyWith(photos: [...photos]..removeAt(at)));
  }

  Future<void> _askToLeave() async {
    if (_askingToLeave) return;
    _askingToLeave = true;
    final bool leave;
    try {
      leave = await widget.onConfirmDiscard?.call(context) ?? true;
    } finally {
      _askingToLeave = false;
    }
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CollageState?>(
    valueListenable: _live,
    builder: (context, live, page) => PopScope(
      canPop: _index == 0 && live == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askToLeave();
      },
      child: page!,
    ),
    child: AbsorbPointer(
      absorbing: _isWriting || _writerLeaving != null,
      child: _page(context),
    ),
  );

  Widget _page(BuildContext context) {
    final colors = context.componentColors;
    final l10n = context.strings;
    final actionStyle = TextStyles.large.copyWith(color: colors.textBase);
    final atHome = _selected == null && _pickedWord == null;
    return Scaffold(
      backgroundColor: colors.backgroundBase,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colors.backgroundBase,
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        title: _shrinkToFit(
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(l10n.cancel, style: actionStyle),
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: l10n.undo,
                    onPressed: _canUndo ? () => _step(-1) : null,
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedUndo03,
                      color: _canUndo ? colors.textBase : colors.textLight,
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: l10n.redo,
                    onPressed: _canRedo ? () => _step(1) : null,
                    icon: HugeIcon(
                      icon: HugeIcons.strokeRoundedRedo03,
                      color: _canRedo ? colors.textBase : colors.textLight,
                    ),
                  ),
                ],
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: _topWordTransition,
                child: TextButton(
                  key: atHome ? _saveKey : const ValueKey("done"),
                  onPressed: atHome
                      ? () => widget.onSave?.call(_state)
                      : () => setState(_letGo),
                  child: Text(
                    atHome ? l10n.save : l10n.done,
                    style: actionStyle.copyWith(color: colors.primary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        maintainBottomViewPadding: true,
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => _stage(constraints.biggest),
              ),
            ),
            SizedBox(
              height: collageControlsHeight,
              child: ValueListenableBuilder<CollageState?>(
                valueListenable: _live,
                child: _isFraming ? null : _controls(_history[_index]),
                builder: (context, _, resting) => resting ?? _controls(_state),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ValueChanged<CollageFrame> _whileOpen(ValueChanged<CollageFrame> change) {
    final part = _framePart;
    final steps = _steps;
    final slider = _slider;
    return (frame) {
      if (_isFraming &&
          part == _framePart &&
          steps == _steps &&
          slider == _slider) {
        change(frame);
      }
    };
  }

  Widget _controls(CollageState state) => CollageControls(
    key: ValueKey(_slider),
    state: state,
    row: _row,
    isFraming: _isFraming && state.style.hasFrame,
    isWriting: _isWriting,
    hasStyles: CollageRive.isReady,
    framePart: _framePart,
    onShapeButton: _nextShape,
    onLayoutButton: _nextLayout,
    onStyleButton: _nextStyle,
    onText: () => _write(null),
    onAdd: widget.onPickPhotos != null && state.photos.length < collageMaxPhotos
        ? _addPhotos
        : null,
    onShape: _setShape,
    onLayout: (layout) {
      HapticFeedback.selectionClick();
      _commit(_state.copyWith(layout: layout));
    },
    onFlip: (flip) {
      HapticFeedback.selectionClick();
      _commit(_state.copyWith(flip: flip));
    },
    onStyle: _setStyle,
    onOpenFrame: () => setState(() {
      _letGo();
      _isFraming = true;
    }),
    onCloseFrame: () {
      _endSlide();
      setState(() => _isFraming = false);
    },
    onFramePart: (part) {
      _endSlide();
      setState(() => _framePart = part);
    },
    onFrameChanging: _whileOpen(_slideFrame),
    onFrame: _whileOpen(_setFrame),
  );

  Widget _stage(Size stage) {
    const margin = EdgeInsets.symmetric(
      horizontal: Spacing.lg,
      vertical: Spacing.md,
    );
    final room = margin.deflateSize(stage);
    _room = Size(math.max(0, room.width), math.max(0, room.height));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _selected == null && _pickedWord == null
          ? null
          : () => setState(_letGo),
      child: SizedBox.expand(
        child: ValueListenableBuilder<CollageState?>(
          valueListenable: _live,
          builder: (context, _, _) {
            final shown = _state;
            _onCanvas = shown;
            final size = _sizeOf(shown);
            final word = _pickedWord;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: CollageCanvas(
                    state: shown,
                    source: widget.source,
                    size: size,
                    room: _room,
                    selected: _selected,
                    pickedWord: _pickedWord,
                    isFollowing: _isSliding,
                    onTapPhoto: _tapPhoto,
                    onTapWord: _tapWord,
                    onMoveWord: (id) => setState(() {
                      _letGo();
                      _pickedWord = id;
                    }),
                    onImageSize: _learnAspect,
                    onChanging: _touched,
                    onChangeEnd: _settle,
                    onCarrying: (isCarrying) =>
                        setState(() => _isCarrying = isCarrying),
                  ),
                ),
                _Tools(
                  spot: _isCarrying || _isWriting
                      ? null
                      : _toolsSpot(shown, stage, size),
                  child: word != null
                      ? CollagePhotoTools.word(
                          onEdit: _steady(() => _write(word)),
                          onRemove: _steady(() => _removeWord(word)),
                        )
                      : CollagePhotoTools.photo(
                          onReplace: _steady(_replaceSelected),
                          onRemove: shown.photos.length > collageMinPhotos
                              ? _steady(_removeSelected)
                              : null,
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  _Spot? _toolsSpot(CollageState state, Size stage, Size size) {
    final canvas = Rect.fromCenter(
      center: stage.center(Offset.zero),
      width: size.width,
      height: size.height,
    );
    final word = _wordOf(state, _pickedWord);
    if (word != null) {
      return _wordSpot(
        collageFittedWord(word, size, corner: collageCornerPart(state)),
        canvas,
        stage,
      );
    }
    final at = state.photos.indexWhere((p) => p.key == _selected);
    if (at < 0) return null;
    final cells = collageSceneOf(state, size).cells;
    if (at >= cells.length) return null;
    final cell = cells[at];
    return collageToolsSpot(
      photo: cell.angle == 0
          ? cell.rect
          : collageLeaning(cell.rect, cell.angle),
      canvas: canvas,
      outer: collageFrameLines(state, size).outer,
      room: _toolsRoom(stage),
      tools: CollagePhotoTools.size,
    );
  }

  Rect _toolsRoom(Size stage) =>
      Rect.fromLTRB(0, -3, stage.width, stage.height);

  _Spot _wordSpot(CollageWord word, Rect canvas, Size stage) {
    const tools = CollagePhotoTools.size;
    final room = collageWordRect(word, canvas.size).shift(canvas.topLeft);
    final middle = room.center;
    final half = room.height / 2;
    final toolsRoom = _toolsRoom(stage);
    final lowest = math.max(toolsRoom.top, toolsRoom.bottom - tools.height);
    final above = middle.dy - half - 10 - tools.height;
    final isAbove = above >= toolsRoom.top;
    return (
      position: Offset(
        (middle.dx - tools.width / 2).clamp(
          8.0,
          math.max(8.0, stage.width - 8 - tools.width),
        ),
        (isAbove ? above : middle.dy + half + 16).clamp(toolsRoom.top, lowest),
      ),
      isAbove: isAbove,
    );
  }

  Widget _shrinkToFit(Widget bar) {
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
          ),
          child: bar,
        ),
      ),
    );
  }
}

typedef _Spot = ({Offset position, bool isAbove});

class _Tools extends StatefulWidget {
  const _Tools({required this.spot, required this.child});

  final _Spot? spot;
  final Widget child;

  @override
  State<_Tools> createState() => _ToolsState();
}

class _ToolsState extends State<_Tools> {
  _Spot? _last;
  Widget? _lastChild;

  @override
  Widget build(BuildContext context) {
    final spot = widget.spot;
    final isUp = spot != null;
    final wasUp = _wasUp;
    _wasUp = isUp;
    if (isUp) {
      _last = spot;
      _lastChild = widget.child;
    }
    final at = _last;
    if (at == null) return const SizedBox.shrink();
    final duration = Duration(milliseconds: isUp ? 160 : 120);
    final curve = isUp ? const Cubic(0.23, 1, 0.32, 1) : Curves.easeOut;
    return AnimatedPositioned(
      left: at.position.dx,
      top: at.position.dy,
      duration: wasUp ? collageGlide : Duration.zero,
      curve: collageGlideCurve,
      child: IgnorePointer(
        ignoring: !isUp,
        child: ExcludeSemantics(
          excluding: !isUp,
          child: AnimatedOpacity(
            opacity: isUp ? 1 : 0,
            duration: duration,
            curve: curve,
            child: AnimatedScale(
              scale: isUp ? 1 : 0.95,
              alignment: at.isAbove
                  ? Alignment.bottomCenter
                  : Alignment.topCenter,
              duration: duration,
              curve: curve,
              child: _lastChild,
            ),
          ),
        ),
      ),
    );
  }

  bool _wasUp = false;
}
