import "dart:math" as math;
import "dart:ui" as ui;
import "dart:ui" show lerpDouble;

import "package:ente_components/ente_components.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/gestures.dart";
import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_photo_view.dart";
import "package:photos/ui/tools/collage/editor/collage_rive.dart";
import "package:photos/ui/tools/collage/editor/collage_scene.dart";
import "package:photos/ui/tools/collage/editor/collage_words.dart";
import "package:rive/rive.dart" as rive;

export "package:photos/ui/tools/collage/editor/collage_photo_view.dart"
    show collageGlide, collageGlideCurve;

final _logger = Logger("CollageCanvas");

const Duration collageHoldDelay = Duration(milliseconds: 300);

const double collageLiftScale = 1.04;
const BoxShadow collageLiftShadow = BoxShadow(
  color: Color(0x4D000000),
  blurRadius: 32,
  offset: Offset(0, 12),
);

const Duration _longestCover = Duration(milliseconds: 700);

const double _wordSlop = 5;

const double _wordCatch = 3;

const double _gripTarget = 44;

bool collageSameButFrame(CollageState a, CollageState b) =>
    identical(a.photos, b.photos) &&
    identical(a.words, b.words) &&
    identical(a.layout, b.layout) &&
    a.shape == b.shape &&
    a.style == b.style &&
    a.flip == b.flip;

class CollageCanvas extends StatefulWidget {
  const CollageCanvas({
    required this.state,
    required this.source,
    required this.size,
    this.selected,
    this.pickedWord,
    this.isFollowing = false,
    this.onTapPhoto,
    this.onTapWord,
    this.onMoveWord,
    this.onImageSize,
    this.onChanging,
    this.onChangeEnd,
    this.onCarrying,
    this.room,
    super.key,
  });

  final CollageState state;
  final CollagePhotoSource source;

  final Size size;

  final Object? selected;

  final String? pickedWord;

  final bool isFollowing;

  final ValueChanged<Object>? onTapPhoto;

  final void Function(String id, {required bool again})? onTapWord;

  final ValueChanged<String>? onMoveWord;

  final void Function(Object key, Size imageSize)? onImageSize;

  final ValueChanged<CollageState>? onChanging;

  final VoidCallback? onChangeEnd;

  final ValueChanged<bool>? onCarrying;

  final Size? room;

  @override
  State<CollageCanvas> createState() => _CollageCanvasState();
}

class _CollageCanvasState extends State<CollageCanvas> {
  final Map<Object, Size> _imageSizes = Map.identity();
  final Map<Object, _PhotoBoxState> _boxes = Map.identity();

  final Set<int> _fingers = {};
  Object? _owner;

  CollageState? _working;

  Offset? _lastFocal;
  double _zoomAtStart = 1;

  Object? _lifted;
  List<CollagePhoto> _orderAtLift = const [];
  int _slotAtLift = 0;
  Rect _rectAtLift = Rect.zero;
  CollageCell? _cellAtLift;
  Offset _fingerAtLift = Offset.zero;
  Offset _finger = Offset.zero;

  Rect? _rectDrawn;

  Object? _floating;

  final Map<String, CollageWord> _wordsDrawn = {};

  final EagerGestureRecognizer _claim = EagerGestureRecognizer();
  final Map<int, Offset> _wordFingers = {};
  String? _word;
  CollageWord? _wordAtStart;

  CollageWord? _wordAsKept;
  Offset _middleAtStart = Offset.zero;
  ({double span, double angle})? _pairAtStart;
  bool _wordMoved = false;
  bool _wordByGrip = false;
  bool _wordWasPicked = false;

  final Map<Object, ({CollagePhoto photo, CollageCell cell})> _leaving =
      Map.identity();

  CollageState? _sceneState;
  Size? _sceneSize;
  late CollageScene _scene;

  CollageState get _base => _working ?? widget.state;

  CollageScene _sceneFor(CollageState state) {
    if (!identical(state, _sceneState) || _sceneSize != widget.size) {
      _scene = collageSceneOf(state, widget.size);
      _sceneState = state;
      _sceneSize = widget.size;
    }
    return _scene;
  }

  List<Rect> _rectsOf(CollageState state) => [
    for (final cell in _sceneFor(state).cells) cell.rect,
  ];

  int _slotOf(CollageState state, Object key) =>
      state.photos.indexWhere((p) => p.key == key);

  Offset _toCanvas(Offset global) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.globalToLocal(global) : global;
  }

  CollageStage? _stage;
  final Map<Object, rive.RenderImage> _pictures = Map.identity();
  final Map<Object, int> _pictureOf = Map.identity();
  int _readings = 0;
  final Map<Object, CollagePictureLink> _links = Map.identity();
  final List<rive.RenderImage> _oldPictures = [];
  Future<void> _reading = Future.value();
  bool _isShown = true;

  CollageState? _boardState;
  late CollageScene _boardScene;

  final Set<Object> _unread = Set.identity();

  bool _wasRived = false;

  final GlobalKey _paper = GlobalKey();
  ({ui.Image image, Color color})? _cover;
  bool _isLifting = false;
  bool _isLate = false;

  bool get _isRived =>
      (_stage?.canDraw(widget.state.style) ?? false) &&
      (_wasRived || widget.state.photos.every((p) => !_isAwaited(p.key)));

  bool _isAwaited(Object key) =>
      _pictures[key] == null &&
      !_unread.contains(key) &&
      (!_isLate || _pictureOf.containsKey(key));

  @override
  void initState() {
    super.initState();
    CollageRive.load().then((file) {
      if (file != null && mounted) setState(() => _openStage(file));
    }).ignore();
  }

  void _openStage(rive.File file) =>
      _stage ??= CollageStage(file, _boardPhotos, _liftCover);

  @override
  void dispose() {
    _isShown = false;
    _claim.dispose();
    _stage?.dispose();
    _cover?.image.dispose();
    for (final picture in [..._pictures.values, ..._oldPictures]) {
      picture.dispose();
    }
    super.dispose();
  }

  void _readPicture(Object key, ui.Image image) {
    final turn = _pictureOf[key] = ++_readings;
    _unread.remove(key);
    final kept = image.clone();
    bool isWanted() =>
        _isShown && _pictureOf[key] == turn && _slotOf(widget.state, key) >= 0;
    _reading = _reading.then((_) async {
      try {
        if (!isWanted()) return;
        final picture = await CollageRive.shown(kept);
        if (!isWanted()) {
          picture?.dispose();
          return;
        }
        if (picture == null) {
          _couldNotRead(key);
          return;
        }
        if (CollageRive.file case final file?) _openStage(file);
        final old = _pictures[key];
        if (old != null) _oldPictures.add(old);
        _pictures[key] = picture;
        if (!_wasRived) {
          if (_isRived) _coverPage(widget.state);
          setState(() {});
        } else {
          _stage?.refresh();
        }
      } catch (e, s) {
        _logger.warning("Could not hand a photo to the style", e, s);
        if (isWanted()) _couldNotRead(key);
      } finally {
        kept.dispose();
      }
    });
  }

  void _couldNotRead(Object key) {
    if (_pictures[key] != null) return;
    setState(() => _unread.add(key));
  }

  void _dropPictures() {
    final keys = Set<Object>.identity()
      ..addAll([for (final photo in widget.state.photos) photo.key]);
    _links.removeWhere((key, _) => !keys.contains(key));
    _pictureOf.removeWhere((key, _) => !keys.contains(key));
    _unread.removeWhere((key) => !keys.contains(key));
    _pictures.removeWhere((key, picture) {
      if (keys.contains(key)) return false;
      _oldPictures.add(picture);
      return true;
    });
    _oldPictures.removeWhere((picture) {
      if (_stage?.holds(picture) ?? false) return false;
      picture.dispose();
      return true;
    });
  }

  CollageScene _boardSceneFor(CollageState state) {
    if (!identical(state, _boardState)) {
      _boardState = state;
      _boardScene = collageSceneOf(
        state,
        Size(collageBoardWidth, collageBoardWidth / state.ratio),
      );
    }
    return _boardScene;
  }

  List<CollageBoardPhoto> _boardPhotos(CollageScene scene) {
    final photos = _boardState?.photos ?? const <CollagePhoto>[];
    final unit = collageBoardWidth / widget.size.width;
    final isTouched = _lastFocal != null && _lifted == null;
    return [
      for (final (i, photo) in photos.indexed)
        if (i < scene.cells.length)
          _boardPhoto(photo, scene.cells[i], unit, isTouched),
    ];
  }

  CollageBoardPhoto _boardPhoto(
    CollagePhoto photo,
    CollageCell home,
    double unit,
    bool isTouched,
  ) {
    final key = photo.key;
    final isHeld = key == _lifted;
    final atLift = _cellAtLift;
    final cell = isHeld && atLift != null
        ? atLift.moved(_rectAtLift.shift(_finger - _fingerAtLift), unit)
        : home;
    final picture = _pictures[key];
    final size = picture == null
        ? Size.zero
        : Size(picture.width.toDouble(), picture.height.toDouble());
    final turning = _links[key]?.turning?.call();
    final CollagePlacement placement;
    if (turning == null || size.isEmpty) {
      placement = collagePlacePhoto(photo, size, cell.rect.size);
    } else {
      final (placement: at, image: from) = turning;
      placement = (
        offset: at.offset * unit,
        angle: at.angle,
        scale: at.scale * unit * from.width / size.width,
      );
    }
    return CollageBoardPhoto(
      key: key,
      cell: cell,
      picture: picture,
      placement: placement,
      isHeld: isHeld,
      isTold: turning != null || isTouched,
    );
  }

  void _coverPage(CollageState shown) {
    final paper = _paper.currentContext?.findRenderObject();
    ui.Image? image;
    try {
      image = (paper as RenderRepaintBoundary?)?.toImageSync(
        pixelRatio: View.of(context).devicePixelRatio,
      );
      _dropCover();
      if (image != null) _cover = (image: image, color: shown.frame.color);
      _isLifting = false;
    } catch (e, s) {
      _logger.warning("Could not cover the page", e, s);
    }
    _isLate = false;
    Future.delayed(_longestCover, () {
      if (!_isShown || _cover?.image != image) return;
      setState(() => _isLate = true);
      if (_wasRived) _liftCover();
    });
  }

  void _liftCover() {
    if (!mounted || _cover == null || _isLifting) return;
    setState(() => _isLifting = true);
  }

  void _dropCover() {
    _cover?.image.dispose();
    _cover = null;
  }

  @override
  void didUpdateWidget(CollageCanvas old) {
    super.didUpdateWidget(old);
    if (!widget.state.style.isLook) {
      _dropCover();
    } else if ((!old.state.style.isLook &&
            (_stage?.canDraw(widget.state.style) ?? false)) ||
        (!_wasRived && _isRived)) {
      _coverPage(old.state);
    }
    final touching =
        _working != null ||
        _lifted != null ||
        _lastFocal != null ||
        _word != null;
    if (touching && collageSameButFrame(widget.state, _working ?? old.state)) {
      if (_working != null) _working = widget.state;
    } else if (touching) {
      final carried = _lifted != null || _wordMoved;
      _working = null;
      _lastFocal = null;
      _lifted = null;
      _floating = null;
      _dropWord();
      if (carried) _tellCarryingLater();
    }
    final floating = _floating;
    if (floating != null &&
        (_slotOf(widget.state, floating) < 0 ||
            _sceneFor(widget.state).cells.length <
                widget.state.photos.length)) {
      _floating = null;
    }
    _sendOff(old);
    _dropPictures();
    _imageSizes.removeWhere(
      (key, _) => widget.state.photos.every((p) => p.key != key),
    );
  }

  void _sendOff(CollageCanvas old) {
    if (_isRived) {
      _leaving.clear();
      return;
    }
    bool isIn(CollageState state, Object key) => _slotOf(state, key) >= 0;
    _leaving.removeWhere((key, _) => isIn(widget.state, key));
    if (identical(old.state, widget.state)) return;
    final photos = old.state.photos;
    if (photos.every((p) => isIn(widget.state, p.key))) return;
    final cells = collageSceneOf(old.state, old.size).cells;
    for (var i = 0; i < photos.length && i < cells.length; i++) {
      final key = photos[i].key;
      if (isIn(widget.state, key)) continue;
      _leaving[key] = (photo: photos[i], cell: cells[i]);
    }
  }

  void _gone(Object key) {
    if (mounted && _leaving.containsKey(key)) {
      setState(() => _leaving.remove(key));
    }
  }

  void _tellCarryingLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCarrying?.call(false);
    });
  }

  void _emit(CollageState next) {
    _working = next;
    widget.onChanging?.call(next);
  }

  void _fingerDown(Object key, PointerDownEvent event) {
    if (_wordFingers.isNotEmpty) return;
    final owner = _boxes[_owner];
    if (_fingers.isEmpty || owner == null) {
      _fingers
        ..clear()
        ..add(event.pointer);
      _owner = key;
      _boxes[key]?.startTouch(event);
    } else if (_lifted == null) {
      _fingers.add(event.pointer);
      owner.joinTouch(event);
    }
  }

  void _fingerUp(PointerEvent event) {
    if (_wordFingers.containsKey(event.pointer)) {
      _wordUp(event);
      return;
    }
    if (!_fingers.remove(event.pointer) || _fingers.isNotEmpty) return;
    final working = _working;
    final lifted = _lifted;
    _owner = null;
    _lastFocal = null;
    _working = null;
    if (!mounted) return;
    final changed = working != null;
    final state = working ?? widget.state;
    if (lifted != null) {
      final slot = _slotOf(state, lifted);
      final rects = _rectsOf(state);
      final home = slot < 0 || slot >= rects.length ? null : rects[slot];
      setState(() {
        _lifted = null;
        if (home == null || _rectDrawn == null || home == _rectDrawn) {
          _floating = null;
        }
      });
    }
    if (changed) widget.onChangeEnd?.call();
    if (lifted != null) widget.onCarrying?.call(false);
  }

  void _reframeStart(Object key, ScaleStartDetails details) {
    final slot = _slotOf(_base, key);
    if (slot < 0 || _lifted != null) return;
    _zoomAtStart = _base.photos[slot].zoom;
    _lastFocal = details.focalPoint;
  }

  void _reframeUpdate(Object key, ScaleUpdateDetails details) {
    final from = _lastFocal;
    final state = _base;
    final slot = _slotOf(state, key);
    final upright = _imageSizes[key];
    if (from == null || slot < 0 || upright == null || _lifted != null) return;
    _lastFocal = details.focalPoint;
    final CollageCell(rect: cell, :angle) = _sceneFor(state).cells[slot];
    if (cell.isEmpty) return;
    final photo = state.photos[slot];
    final image = photo.isSideways ? upright.flipped : upright;
    final next = _reframed(
      photo,
      image: image,
      cell: cell.size,
      from: collageInBox(_toCanvas(from), cell, angle),
      to: collageInBox(_toCanvas(details.focalPoint), cell, angle),
      zoom: (_zoomAtStart * details.scale).clamp(1.0, CollagePhoto.maxZoom),
    );
    final shown = collageClampFocus(
      image: image,
      cell: cell.size,
      focus: photo.focus,
      zoom: photo.zoom,
    );
    if (_sameFocus(next.focus, shown) && next.zoom == photo.zoom) return;
    _emit(state.copyWith(photos: [...state.photos]..[slot] = next));
  }

  void _lift(Object key, LongPressStartDetails details) {
    final state = _base;
    final slot = _slotOf(state, key);
    if (slot < 0 || _fingers.length != 1) return;
    if (_sceneFor(state).cells[slot].isPage) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _lifted = _floating = key;
      _rectDrawn = null;
      _lastFocal = null;
      _orderAtLift = state.photos;
      _slotAtLift = slot;
      _rectAtLift = _rectsOf(state)[slot];
      _cellAtLift = _sceneFor(state).cells[slot];
      _fingerAtLift = _finger = _toCanvas(details.globalPosition);
    });
    widget.onCarrying?.call(true);
  }

  void _carry(Object key, LongPressMoveUpdateDetails details) {
    if (_lifted != key) return;
    final finger = _toCanvas(details.globalPosition);
    setState(() => _finger = finger);
    final state = _base;
    if (state.photos.length != _orderAtLift.length) return;
    final over = _rectsOf(state).lastIndexWhere((r) => r.contains(finger));
    if (over < 0 || state.photos[over].key == key) return;
    final order = [..._orderAtLift];
    order[_slotAtLift] = _orderAtLift[over];
    order[over] = _orderAtLift[_slotAtLift];
    HapticFeedback.selectionClick();
    _emit(state.copyWith(photos: order));
  }

  void _settled(Object key) {
    if (_floating == key && _lifted == null && mounted) {
      setState(() => _floating = null);
    }
  }

  void _wordDown(String id, PointerDownEvent event, {required bool byGrip}) {
    if (_lifted != null || _wordFingers.isNotEmpty) return;
    final owner = _owner;
    if (_fingers.isNotEmpty && owner != null) {
      _fingerDown(owner, event);
      return;
    }
    _word = id;
    _wordMoved = false;
    _wordByGrip = byGrip;
    _wordWasPicked = widget.pickedWord == id;
    _joinWord(event);
  }

  void _joinWord(PointerDownEvent event) {
    _claim.addPointer(event);
    _wordFingers[event.pointer] = _toCanvas(event.position);
    if (_wordFingers.length > 1) _wordByGrip = false;
    _holdWord();
  }

  void _holdWord() {
    final at = _base.words.indexWhere((w) => w.id == _word);
    _wordAtStart = at < 0
        ? null
        : collageFittedWord(
            _base.words[at],
            widget.size,
            corner: collageCornerPart(_base),
            pull: _wordMoved ? 0 : 1,
          );
    _wordAsKept = at < 0 ? null : _base.words[at];
    _middleAtStart = _wordMiddle();
    _pairAtStart = _wordPair();
  }

  void _dropWord() {
    _word = null;
    _wordAtStart = null;
    _wordAsKept = null;
    _wordMoved = false;
    _wordFingers.clear();
  }

  Offset _wordMiddle() =>
      _wordFingers.values.reduce((a, b) => a + b) /
      _wordFingers.length.toDouble();

  ({double span, double angle})? _wordPair() {
    if (_wordFingers.length < 2) return null;
    final fingers = _wordFingers.values.take(2).toList();
    final apart = fingers[1] - fingers[0];
    return (span: apart.distance, angle: apart.direction);
  }

  void _wordMove(PointerMoveEvent event) {
    final id = _word;
    var word = _wordAtStart;
    if (id == null || !_wordFingers.containsKey(event.pointer)) return;
    _wordFingers[event.pointer] = _toCanvas(event.position);
    final kept = _wordAsKept;
    if (word == null || kept == null) return;
    final middle = _wordMiddle();
    final moved = middle - _middleAtStart;
    if (!_wordMoved) {
      if (_wordFingers.length < 2 && moved.distance < _wordSlop) return;
      _wordMoved = true;
      _wordAtStart = word = _wordsDrawn[id] ?? word;
      widget.onMoveWord?.call(id);
      widget.onCarrying?.call(true);
    }
    final size = widget.size;
    final pair = _wordPair();
    final pairAtStart = _pairAtStart;
    Offset? center;
    double? letters;
    double? angle;
    if (_wordByGrip) {
      final heart = Offset(
        word.center.dx * size.width,
        word.center.dy * size.height,
      );
      final before = _middleAtStart - heart;
      final now = middle - heart;
      if (before.distance > 0) {
        letters = word.size * now.distance / before.distance;
        angle = word.angle + _shortTurn(now.direction - before.direction);
      }
    } else {
      center = Offset(
        (word.center.dx + moved.dx / size.width).clamp(0.0, 1.0),
        (word.center.dy + moved.dy / size.height).clamp(0.0, 1.0),
      );
      if (pair != null && pairAtStart != null && pairAtStart.span > 0) {
        letters = word.size * pair.span / pairAtStart.span;
        angle = word.angle + _shortTurn(pair.angle - pairAtStart.angle);
      }
    }
    if (angle != null) {
      final near = (angle / 90).roundToDouble() * 90;
      if ((angle - near).abs() < _wordCatch) angle = near;
    }
    final next = _heldWord(
      kept,
      center: center ?? word.center,
      angle: angle ?? word.angle,
      grown: letters == null ? 1 : letters / word.size,
    );
    _emit(
      _base.copyWith(
        words: [for (final w in _base.words) w.id == id ? next : w],
      ),
    );
  }

  CollageWord _heldWord(
    CollageWord kept, {
    required Offset center,
    required double angle,
    required double grown,
  }) {
    final size = widget.size;
    final corner = collageCornerPart(_base);
    CollageWord fitted(CollageWord word) =>
        collageFittedWord(word, size, corner: corner, pull: 0);
    final turned = kept.copyWith(center: center, angle: angle);
    final free = turned.copyWith(isFreeAcross: true, isFreeDown: true);
    final less = (_wordAtStart ?? kept).size / fitted(kept).size;
    final before = fitted(turned).size * less;
    final double asked = (before * grown).clamp(
      math.min(CollageWord.minSize, before),
      CollageWord.maxSize,
    );
    final shown = fitted(free.copyWith(size: asked)).size;
    final isMadeToFit = before != kept.size;
    late CollageWord held;
    late CollageWord seen;
    search:
    for (final (isAcross, isDown) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      for (final letters in [if (isMadeToFit) kept.size, shown]) {
        held = turned.copyWith(
          size: letters,
          isFreeAcross: isAcross,
          isFreeDown: isDown,
        );
        seen = fitted(held);
        final off = (seen.size / shown - 1).abs();
        final place = fitted(free.copyWith(size: seen.size)).center;
        final isOwn = isMadeToFit && less == 1 && letters == kept.size;
        if (off < (isOwn && seen.size != letters ? 0.03 : 1e-6) &&
            (seen.center - place).distance < 1e-6) {
          break search;
        }
      }
    }
    bool isSame(Offset center) =>
        (fitted(held.copyWith(center: center)).center - seen.center).distance <
        1e-6;
    final x = Offset(kept.center.dx, seen.center.dy);
    final y = Offset(isSame(x) ? x.dx : seen.center.dx, kept.center.dy);
    return held.copyWith(center: isSame(y) ? y : Offset(y.dx, seen.center.dy));
  }

  void _wordUp(PointerEvent event) {
    _wordFingers.remove(event.pointer);
    if (_wordFingers.isNotEmpty) {
      _holdWord();
      return;
    }
    final id = _word;
    final moved = _wordMoved;
    final changed = _working != null;
    final again = _wordWasPicked && !_wordByGrip;
    _dropWord();
    _working = null;
    if (!mounted || id == null) return;
    if (moved) {
      if (changed) widget.onChangeEnd?.call();
      widget.onCarrying?.call(false);
    } else if (event is PointerUpEvent) {
      widget.onTapWord?.call(id, again: again);
    }
  }

  String _signOf(CollageState state) => [
    state.style.name,
    state.shape.name,
    if (state.isStrip) state.layout.id,
    if (state.style.isLook) "${state.photos.length} ${state.flip}",
  ].join("|");

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final scene = _sceneFor(state);
    if (scene.cells.length < state.photos.length) {
      return const SizedBox.shrink();
    }
    final style = state.style;
    final size = widget.size;
    final glide = widget.isFollowing ? Duration.zero : collageGlide;
    final count = state.photos.length;
    final isLit = style == CollageStyle.magnets;
    final isAfloat = _floating != null;
    int depth(Object key) => key == _floating
        ? 2
        : key == widget.selected && !style.isLook
        ? 1
        : 0;
    final slots = [
      for (var level = 0; level < 3; level++)
        for (var i = 0; i < count; i++)
          if (depth(state.photos[i].key) == level) i,
    ];
    Widget photo(int i) => _positioned(i, scene, glide);
    final corners = BorderRadius.circular(scene.radius);
    final stage = _stage;
    final cover = _cover;
    final isRived = _wasRived = _isRived;
    stage?.show(
      _boardSceneFor(state),
      _signOf(state),
      isShown: isRived,
      isFollowing: widget.isFollowing,
      isCalm: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    );
    bool isAbove(int i) => isLit && state.photos[i].key == _floating;

    return AnimatedContainer(
      duration: glide,
      curve: collageGlideCurve,
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        color: state.frame.color,
        borderRadius: corners,
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
          BoxShadow(color: Color(0x14000000), blurRadius: 2),
        ],
      ),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (_wordFingers.isNotEmpty &&
              !_wordFingers.containsKey(event.pointer)) {
            _joinWord(event);
          }
        },
        onPointerMove: _wordMove,
        onPointerUp: _fingerUp,
        onPointerCancel: _fingerUp,
        child: TweenAnimationBuilder<BorderRadius?>(
          tween: BorderRadiusTween(end: corners),
          duration: glide,
          curve: collageGlideCurve,
          builder: (context, rounded, child) => ClipRRect(
            borderRadius: rounded!,
            clipBehavior: isAfloat ? Clip.none : Clip.antiAlias,
            child: child,
          ),
          child: RepaintBoundary(
            key: _paper,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (stage != null)
                  Positioned.fill(
                    key: const ValueKey("rive"),
                    child: IgnorePointer(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final page = constraints.biggest;
                          final room = widget.room ?? size;
                          stage.resize(page);
                          return OverflowBox(
                            minWidth: room.width,
                            maxWidth: room.width,
                            minHeight: room.height,
                            maxHeight: room.height,
                            child: rive.RiveArtboardWidget(
                              artboard: stage.anyArtboard,
                              painter: stage,
                              renderResolution:
                                  const rive.RenderResolution.layout(),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                for (final MapEntry(:key, :value) in _leaving.entries)
                  if (!isRived)
                    Positioned.fromRect(
                      key: ValueKey(("leaving", key)),
                      rect: value.cell.rect,
                      child: _Leaving(
                        onGone: () => _gone(key),
                        child: ClipRRect(
                          borderRadius: value.cell.corners,
                          child: CollagePhotoView(
                            photo: value.photo,
                            source: widget.source,
                            placeholder: context.componentColors.fillLight,
                          ),
                        ),
                      ),
                    ),
                for (final i in slots)
                  if (!isAbove(i)) photo(i),
                Positioned.fill(
                  key: const ValueKey("words"),
                  child: LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final word in state.words)
                          _placedWord(
                            word,
                            constraints.biggest,
                            collageCornerPart(state),
                            glide,
                          ),
                      ],
                    ),
                  ),
                ),
                for (final i in slots)
                  if (isAbove(i)) photo(i),
                if (cover != null)
                  Positioned.fill(
                    key: ValueKey(cover.image),
                    child: IgnorePointer(
                      ignoring: _isLifting,
                      child: AnimatedOpacity(
                        opacity: _isLifting ? 0 : 1,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        onEnd: () => setState(_dropCover),
                        child: ColoredBox(
                          color: cover.color,
                          child: RawImage(
                            image: cover.image,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _positioned(int i, CollageScene scene, Duration glide) {
    final state = widget.state;
    final photo = state.photos[i];
    final cell = scene.cells[i];
    final key = photo.key;
    final bleed = !state.style.isLook && state.frame.inner <= 0 ? 0.5 : 0.0;
    final isLifted = key == _lifted;
    final rect = isLifted
        ? _rectAtLift.shift(_finger - _fingerAtLift)
        : cell.rect;
    if (isLifted) _rectDrawn = rect;
    return AnimatedPositioned.fromRect(
      key: ValueKey(key),
      rect: rect.inflate(cell.matPad + bleed),
      duration: isLifted ? Duration.zero : glide,
      curve: collageGlideCurve,
      onEnd: () => _settled(key),
      child: _PhotoBox(
        canvas: this,
        photo: photo,
        cell: cell,
        glide: glide,
        number: i + 1,
        isLifted: isLifted,
      ),
    );
  }

  Widget _placedWord(
    CollageWord word,
    Size size,
    double corner,
    Duration glide,
  ) {
    final isHeld = word.id == _word && _wordMoved;
    return TweenAnimationBuilder<_WordPlace>(
      key: ValueKey(word.id),
      tween: _WordPlaceTween(
        end: (
          home: word.home,
          center: word.center,
          corner: corner,
          pull: isHeld ? 0 : 1,
        ),
      ),
      duration: isHeld ? Duration.zero : glide,
      curve: collageGlideCurve,
      builder: (context, place, _) {
        final fitted = collageFittedWord(
          word.copyWith(center: place.center),
          size,
          corner: place.corner,
          pull: place.pull,
        );
        _wordsDrawn[word.id] = fitted;
        final box = collageWordBox(fitted, size.width);
        const room = _gripTarget / 2;
        return Positioned(
          key: ValueKey(word.id),
          left: fitted.center.dx * size.width - box.width / 2 - room,
          top: fitted.center.dy * size.height - box.height / 2 - room,
          width: box.width + 2 * room,
          height: box.height + 2 * room,
          child: _WordBox(
            canvas: this,
            word: fitted,
            canvasWidth: size.width,
            isPicked: word.id == widget.pickedWord,
          ),
        );
      },
    );
  }
}

typedef _WordPlace = ({
  CollageWord home,
  Offset center,
  double corner,
  double pull,
});

class _WordPlaceTween extends Tween<_WordPlace> {
  _WordPlaceTween({super.end});

  @override
  _WordPlace transform(double t) => lerp(t);

  @override
  _WordPlace lerp(double t) {
    final (from, to) = (begin!, end!);
    if (!identical(from.home, to.home)) return to;
    return (
      home: to.home,
      center: Offset.lerp(from.center, to.center, t)!,
      corner: lerpDouble(from.corner, to.corner, t)!,
      pull: lerpDouble(from.pull, to.pull, t)!,
    );
  }
}

double _shortTurn(double radians) {
  final degrees = radians * 180 / math.pi;
  return (degrees + 540) % 360 - 180;
}

class _Leaving extends StatelessWidget {
  const _Leaving({required this.onGone, required this.child});

  final VoidCallback onGone;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 160),
        curve: Curves.ease,
        onEnd: onGone,
        builder: (context, left, child) => Opacity(
          opacity: left,
          child: Transform.scale(scale: 0.96 + 0.04 * left, child: child),
        ),
        child: child,
      ),
    ),
  );
}

class _BoxPainter extends CustomPainter {
  _BoxPainter(this.sign, this.draw);

  final Object sign;
  final void Function(Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isEmpty) draw(canvas, size);
  }

  @override
  bool shouldRepaint(_BoxPainter old) => old.sign != sign;
}

class _WordBox extends StatelessWidget {
  const _WordBox({
    required this.canvas,
    required this.word,
    required this.canvasWidth,
    required this.isPicked,
  });

  final _CollageCanvasState canvas;
  final CollageWord word;
  final double canvasWidth;
  final bool isPicked;

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    const room = _gripTarget / 2;
    return Transform.rotate(
      angle: word.angle * math.pi / 180,
      child: Stack(
        children: [
          Positioned.fill(
            left: room,
            top: room,
            right: room,
            bottom: room,
            child: Semantics(
              button: true,
              selected: isPicked,
              label: word.text,
              onTap: () =>
                  canvas.widget.onTapWord?.call(word.id, again: isPicked),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) =>
                    canvas._wordDown(word.id, event, byGrip: false),
                child: CustomPaint(
                  painter: _BoxPainter((word, canvasWidth), (c, size) {
                    c.translate(size.width / 2, size.height / 2);
                    paintCollageWord(c, word, canvasWidth);
                  }),
                ),
              ),
            ),
          ),
          if (isPicked) ...[
            Positioned.fill(
              left: room - 5,
              top: room - 5,
              right: room - 5,
              bottom: room - 5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.primary, width: 2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              width: _gripTarget,
              height: _gripTarget,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) =>
                    canvas._wordDown(word.id, event, byGrip: true),
                child: Center(
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.primary, width: 2.5),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x59000000),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

CollagePhoto _reframed(
  CollagePhoto photo, {
  required Size image,
  required Size cell,
  required Offset from,
  required Offset to,
  required double zoom,
}) {
  var focus = photo.focus;
  if (zoom != photo.zoom) {
    final before = collagePhotoSourceRect(
      image: image,
      cell: cell,
      focus: focus,
      zoom: photo.zoom,
    );
    final after = collagePhotoSourceRect(
      image: image,
      cell: cell,
      focus: focus,
      zoom: zoom,
    );
    final fx = from.dx / cell.width;
    final fy = from.dy / cell.height;
    final under = Offset(
      before.left + fx * before.width,
      before.top + fy * before.height,
    );
    focus = collageClampFocus(
      image: image,
      cell: cell,
      focus: Offset(
        (under.dx + (0.5 - fx) * after.width) / image.width,
        (under.dy + (0.5 - fy) * after.height) / image.height,
      ),
      zoom: zoom,
    );
  }
  return photo.copyWith(
    focus: collagePanFocus(
      image: image,
      cell: cell,
      focus: focus,
      zoom: zoom,
      delta: to - from,
    ),
    zoom: zoom,
  );
}

bool _sameFocus(Offset a, Offset b) =>
    (a.dx - b.dx).abs() < 1e-9 && (a.dy - b.dy).abs() < 1e-9;

class _HoldRecognizer extends LongPressGestureRecognizer {
  _HoldRecognizer({super.debugOwner}) : super(duration: collageHoldDelay);

  bool _won = false;

  @override
  void acceptGesture(int pointer) {
    _won = true;
    super.acceptGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _won = false;
    super.didStopTrackingLastPointer(pointer);
  }

  void giveUp() {
    final pointer = primaryPointer;
    if (_won || pointer == null) return;
    if (state != GestureRecognizerState.possible) return;
    resolve(GestureDisposition.rejected);
    stopTrackingPointer(pointer);
  }
}

class _PhotoBox extends StatefulWidget {
  const _PhotoBox({
    required this.canvas,
    required this.photo,
    required this.cell,
    required this.glide,
    required this.number,
    required this.isLifted,
  });

  final _CollageCanvasState canvas;
  final CollagePhoto photo;
  final CollageCell cell;
  final Duration glide;

  final int number;
  final bool isLifted;

  @override
  State<_PhotoBox> createState() => _PhotoBoxState();
}

class _PhotoBoxState extends State<_PhotoBox> {
  late final ScaleGestureRecognizer _scale;
  late final _HoldRecognizer _hold;
  late final TapGestureRecognizer _tap;

  Object get _key => widget.photo.key;
  _CollageCanvasState get _canvas => widget.canvas;

  @override
  void initState() {
    super.initState();
    _scale = ScaleGestureRecognizer(debugOwner: this)
      ..onStart = ((d) => _canvas._reframeStart(_key, d))
      ..onUpdate = (d) => _canvas._reframeUpdate(_key, d);
    _hold = _HoldRecognizer(debugOwner: this)
      ..onLongPressStart = ((d) => _canvas._lift(_key, d))
      ..onLongPressMoveUpdate = (d) => _canvas._carry(_key, d);
    _tap = TapGestureRecognizer(debugOwner: this)
      ..onTap = () => _canvas.widget.onTapPhoto?.call(_key);
    _canvas._boxes[_key] = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    _scale.gestureSettings = settings;
    _hold.gestureSettings = settings;
    _tap.gestureSettings = settings;
  }

  @override
  void dispose() {
    if (identical(_canvas._boxes[_key], this)) _canvas._boxes.remove(_key);
    _scale.dispose();
    _hold.dispose();
    _tap.dispose();
    super.dispose();
  }

  void startTouch(PointerDownEvent event) {
    _scale.addPointer(event);
    _hold.addPointer(event);
    _tap.addPointer(event);
  }

  void joinTouch(PointerDownEvent event) {
    _hold.giveUp();
    _scale.addPointer(event);
  }

  @override
  Widget build(BuildContext context) {
    final cell = widget.cell;
    final isLifted = widget.isLifted;
    return Semantics(
      button: true,
      selected: _key == _canvas.widget.selected,
      label: context.strings.photoViewerFilmstripPosition(
        current: widget.number,
        total: _canvas.widget.state.photos.length,
      ),
      onTap: () => _canvas.widget.onTapPhoto?.call(_key),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => _canvas._fingerDown(_key, event),
        child: AnimatedRotation(
          turns: isLifted ? 0 : cell.angle / 360,
          duration: collageGlide,
          curve: collageGlideCurve,
          child: AnimatedScale(
            scale: isLifted ? collageLiftScale : 1,
            duration: collageGlide,
            curve: collageGlideCurve,
            child: AnimatedPadding(
              padding: EdgeInsets.all(cell.matPad),
              duration: widget.glide,
              curve: collageGlideCurve,
              child: _print(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _print(BuildContext context) {
    final colors = context.componentColors;
    final cell = widget.cell;
    final corners = cell.corners;
    final isLifted = widget.isLifted;
    final isSelected = _key == _canvas.widget.selected;
    final isLook = _canvas.widget.state.style.isLook;
    return AnimatedContainer(
      duration: widget.glide,
      curve: collageGlideCurve,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: isLifted && !isLook ? const [collageLiftShadow] : null,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CollagePhotoView(
            photo: widget.photo,
            source: _canvas.widget.source,
            placeholder: colors.fillLight,
            isHidden: isLook,
            link: _canvas._links[_key] ??= CollagePictureLink(),
            onImage: (image) => _canvas._readPicture(_key, image),
            onImageSize: (size) {
              _canvas._imageSizes[_key] = size;
              _canvas.widget.onImageSize?.call(_key, size);
            },
          ),
          AnimatedOpacity(
            opacity: isSelected ? 1 : 0,
            duration: const Duration(milliseconds: 120),
            child: DecoratedBox(
              key: ValueKey(("ring", _key)),
              decoration: BoxDecoration(
                borderRadius: corners,
                border: Border.all(color: colors.primary, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
