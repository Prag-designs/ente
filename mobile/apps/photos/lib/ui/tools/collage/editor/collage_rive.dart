import "dart:async";
import "dart:io";
import "dart:math" as math;
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter/widgets.dart";
import "package:logging/logging.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_scene.dart";
import "package:rive/rive.dart" as rive;

final _logger = Logger("CollageRive");

const double collageBoardWidth = 1080;
const int _slotCount = 9;
const double _moveTime = 0.32;
const double _blendTime = 0.22;

abstract final class CollageRive {
  static const _asset = "assets/collage/collage.riv";

  static rive.File? _file;
  static Future<rive.File?>? _loading;

  static rive.File? get file => _file;

  static bool isReady = false;

  static Future<rive.File?> load() async {
    final file = await (_loading ??= _load());
    if (file == null) _loading = null;
    return file;
  }

  static Future<rive.File?> _load() async {
    try {
      if (!rive.RiveNative.isInitialized || !rive.Factory.rive.isSupported) {
        return null;
      }
      _file = await rive.File.asset(_asset, riveFactory: rive.Factory.rive);
      isReady = _file != null;
      return _file;
    } catch (e, s) {
      _logger.warning("Could not load the collage styles", e, s);
      return null;
    }
  }

  static const double _shownSide = 1600;

  static Future<rive.RenderImage?> shown(ui.Image image) async {
    if (await load() == null) return null;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    final scale = _shownSide / size.longestSide;
    if (scale >= 1) return picture(image);
    final small = Size(
      math.max(1, (size.width * scale).roundToDouble()),
      math.max(1, (size.height * scale).roundToDouble()),
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Offset.zero & size,
      Offset.zero & small,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final drawing = recorder.endRecording();
    final shrunk = await drawing.toImage(
      small.width.round(),
      small.height.round(),
    );
    drawing.dispose();
    try {
      return await picture(shrunk);
    } finally {
      shrunk.dispose();
    }
  }

  static Future<rive.RenderImage?> picture(ui.Image image) async {
    final isRaw = Platform.isIOS;
    final pixels = await image.toByteData(
      format: isRaw ? ui.ImageByteFormat.rawRgba : ui.ImageByteFormat.png,
    );
    if (pixels == null) return null;
    return rive.Factory.rive.decodeImage(
      isRaw
          ? _bitmap(pixels, image.width, image.height)
          : Uint8List.sublistView(pixels),
    );
  }

  static Uint8List _bitmap(ByteData pixels, int width, int height) {
    const start = 122;
    final file = Uint8List(start + pixels.lengthInBytes);
    final head = ByteData.sublistView(file)..setUint16(0, 0x424D);
    for (final (at, value) in [
      (2, file.length),
      (10, start),
      (14, start - 14),
      (18, width),
      (22, -height),
      (26, 1 | 32 << 16),
      (30, 3),
      (34, pixels.lengthInBytes),
      (54, 0x000000FF),
      (58, 0x0000FF00),
      (62, 0x00FF0000),
      (66, 0xFF000000),
      (70, 0x73524742),
    ]) {
      head.setInt32(at, value, Endian.little);
    }
    return file..setAll(start, Uint8List.sublistView(pixels));
  }
}

class CollageBoardPhoto {
  const CollageBoardPhoto({
    required this.key,
    required this.cell,
    required this.picture,
    required this.placement,
    this.isHeld = false,
    this.isTold = false,
  });

  final Object key;
  final CollageCell cell;
  final rive.RenderImage? picture;
  final CollagePlacement placement;
  final bool isHeld;
  final bool isTold;
}

class _Slot {
  _Slot(this._photo)
    : show = _photo.number("show")!,
      held = _photo.boolean("held")!,
      picture = _photo.image("picture")!,
      numbers = {for (final name in _names) name: _photo.number(name)!};

  final rive.ViewModelInstance _photo;

  static const _names = [
    "x",
    "y",
    "width",
    "height",
    "corner",
    "turn",
    "pictureX",
    "pictureY",
    "pictureScale",
    "pictureTurn",
    "pad",
    "paper",
    ..._times,
  ];
  static const _times = ["moveTime", "shapeTime", "pictureTime"];

  final rive.ViewModelInstanceNumber show;
  final rive.ViewModelInstanceBoolean held;
  final rive.ViewModelInstanceAssetImage picture;
  final Map<String, rive.ViewModelInstanceNumber> numbers;

  Object? key;
  rive.RenderImage? has;
  Map<String, double>? at;
  bool isFresh = true;
  double goneAt = -1;

  void letGo() {
    picture.value = null;
    has = null;
    at = null;
  }

  void dispose() {
    letGo();
    for (final value in [show, held, picture, ...numbers.values]) {
      value.dispose();
    }
    _photo.dispose();
  }

  void put(Map<String, double> values, {bool isAtOnce = false}) {
    for (final MapEntry(key: name, :value) in values.entries) {
      numbers[name]!.value = isAtOnce && _times.contains(name) ? 0 : value;
    }
  }
}

class CollageBoard {
  CollageBoard._(this.style, this.artboard, this._machine, this._data)
    : _toggle = _data.boolean(
        style == CollageStyle.magnets ? "magnets" : "decor",
      )!,
      _slots = [
        for (var i = 1; i <= _slotCount; i++)
          _Slot(_data.viewModel("photo$i")!),
      ];

  static CollageBoard? of(rive.File file, CollageStyle style) {
    final artboard = file.artboard(switch (style) {
      CollageStyle.torn => "Torn",
      CollageStyle.magnets => "Magnets",
      CollageStyle.stamps => "Stamps",
      CollageStyle.grain => "Grain",
      CollageStyle.none => "",
    });
    final machine = artboard?.defaultStateMachine();
    final data = artboard == null
        ? null
        : file.defaultArtboardViewModel(artboard)?.createDefaultInstance();
    if (artboard == null || machine == null || data == null) return null;
    machine.bindViewModelInstance(data);
    return CollageBoard._(style, artboard, machine, data)..reset();
  }

  final CollageStyle style;
  final rive.Artboard artboard;
  final rive.StateMachine _machine;
  final rive.ViewModelInstance _data;
  final rive.ViewModelInstanceBoolean _toggle;
  final List<_Slot> _slots;
  final Map<String, rive.ViewModelInstanceNumber> _numbers = {};
  final Map<String, rive.ViewModelInstanceColor> _colors = {};

  double _clock = 0;
  double _handsOff = 0;
  double _touched = 0;
  double _shownFrom = 0;
  double _decorMoved = -1;
  String _decorSign = "";
  CollageScene? _decor;

  bool get _stepsAside =>
      style == CollageStyle.magnets || style == CollageStyle.stamps;

  bool get isBusy => _clock - _touched < 1;

  void touch() => _touched = _clock;

  bool holds(rive.RenderImage picture) =>
      _slots.any((slot) => identical(slot.has, picture));

  void reset() {
    for (final slot in _slots) {
      slot
        ..key = null
        ..goneAt = -1
        ..show.value = 0
        ..held.value = false;
    }
    _toggle.value = false;
    _machine.advanceAndApply(1);
    _shownFrom = _clock;
    _decorSign = "";
    _decor = null;
  }

  void settle(void Function(double seconds) step) {
    for (var i = 0; i < 3; i++) {
      step(1);
    }
    touch();
  }

  void letGo() {
    reset();
    for (final slot in _slots) {
      slot.letGo();
    }
  }

  void dispose() {
    for (final slot in _slots) {
      slot.dispose();
    }
    for (final value in [_toggle, ..._numbers.values, ..._colors.values]) {
      value.dispose();
    }
    _machine.dispose();
    _data.dispose();
    artboard.dispose();
  }

  void _seat(List<CollageBoardPhoto> photos) {
    final keys = {for (final photo in photos) photo.key};
    final left = <_Slot>[];
    for (final slot in _slots) {
      if (slot.key != null && !keys.contains(slot.key)) {
        slot
          ..key = null
          ..held.value = false
          ..goneAt = _clock;
        left.add(slot);
      }
    }
    final fresh = [
      for (final photo in photos)
        if (_slots.every((slot) => slot.key != photo.key)) photo,
    ];
    final isSwap = fresh.length == left.length;
    for (final photo in fresh) {
      final slot = isSwap
          ? left.removeAt(0)
          : _slots.firstWhere(
              (s) => s.key == null && _clock - s.goneAt > 0.2,
              orElse: () => _slots.firstWhere((s) => s.key == null),
            );
      slot
        ..key = photo.key
        ..isFresh = true;
    }
    for (final slot in _slots) {
      if (slot.key == null) slot.show.value = 0;
    }
  }

  _Slot _slotOf(Object key) => _slots.firstWhere((slot) => slot.key == key);

  void _stack(List<CollageBoardPhoto> photos) {
    if (photos.any((photo) => photo.isHeld)) _handsOff = _clock + 0.4;
    final now = [for (final photo in photos) _slotOf(photo.key)];
    final order = [
      for (final slot in _slots)
        if (now.contains(slot)) slot,
    ];
    var isInOrder = true;
    for (var i = 0; i < now.length; i++) {
      isInOrder = isInOrder && identical(now[i], order[i]);
    }
    if (_clock < _handsOff || isInOrder) return;
    final was = [
      for (final slot in now)
        (
          key: slot.key,
          has: slot.has,
          at: slot.at,
          isFresh: slot.isFresh || slot.at == null || slot.has == null,
        ),
    ];
    var wait = 0.001;
    for (final (i, slot) in order.indexed) {
      final show = was[i].isFresh ? 0.0 : 1.0;
      if (slot.show.value != show) {
        slot.show.value = show;
        wait = 1;
      }
      slot
        ..key = was[i].key
        ..isFresh = was[i].isFresh
        ..held.value = false
        ..put({for (final name in _Slot._times) name: 0});
    }
    _machine.advanceAndApply(0.001);
    for (final (i, slot) in order.indexed) {
      if (was[i].isFresh) continue;
      slot
        ..picture.value = was[i].has
        ..has = was[i].has
        ..at = was[i].at
        ..put(was[i].at!, isAtOnce: true);
    }
    _machine.advanceAndApply(wait);
  }

  Map<String, double> _numbersOf(CollageBoardPhoto photo, bool isAtOnce) {
    final CollageBoardPhoto(:cell, :placement, :isHeld, :isTold) = photo;
    final rect = cell.rect;
    final (pad, paper) = switch (cell.mat) {
      CollageMat.none => (0.0, 0.0),
      CollageMat.stamp => (_stampPaper(rect.width), _stampPaper(rect.height)),
      CollageMat.wide => (cell.matPad, 1.0),
      CollageMat.tall => (cell.matPad, 2.0),
      CollageMat.square => (cell.matPad, 3.0),
      CollageMat.round => (cell.matPad, 4.0),
    };
    return {
      "x": rect.center.dx,
      "y": rect.center.dy,
      "width": rect.width,
      "height": rect.height,
      "corner": cell.corners.topLeft.x,
      "turn": isHeld ? 0 : cell.angle * math.pi / 180,
      "pictureX": placement.offset.dx,
      "pictureY": placement.offset.dy,
      "pictureScale": placement.scale,
      "pictureTurn": placement.angle * math.pi / 180,
      "pad": pad,
      "paper": paper,
      "moveTime": isHeld || isAtOnce ? 0 : _moveTime,
      "shapeTime": isAtOnce ? 0 : _moveTime,
      "pictureTime": isTold || isAtOnce ? 0 : _moveTime,
    };
  }

  void step({
    required double height,
    required CollageScene scene,
    required String sign,
    required List<CollageBoardPhoto> photos,
    required double seconds,
    bool isFollowing = false,
    bool isCalm = false,
  }) {
    _clock += seconds;
    artboard
      ..width = collageBoardWidth
      ..height = height;
    _seat(photos);
    if (style == CollageStyle.stamps) _stack(photos);
    for (final photo in photos) {
      final slot = _slotOf(photo.key);
      final picture = photo.picture;
      if (picture == null) {
        slot.show.value = 0;
        continue;
      }
      final values = _numbersOf(photo, isFollowing || isCalm);
      if (!identical(slot.has, picture)) {
        if (!slot.isFresh) values["pictureTime"] = 0;
        slot
          ..picture.value = picture
          ..has = picture;
      }
      slot
        ..put(values, isAtOnce: slot.isFresh)
        ..at = values
        ..isFresh = false
        ..held.value = photo.isHeld
        ..show.value = 1;
    }

    final isCarried = _stepsAside && photos.any((photo) => photo.isHeld);
    if (_decorSign != sign || isCarried) {
      touch();
      _decorSign = sign;
      _decorMoved = _clock;
    }
    final away = isCalm ? 10.0 : _clock - _decorMoved;
    if (away >= 0.13 || _decor == null) _decor = scene;
    _place(_decor!);
    if (style == CollageStyle.magnets || style == CollageStyle.stamps) {
      _number("wallY", height / 2);
      _number("wallScale", math.max(1, height / 1350));
    }
    if (style == CollageStyle.stamps) _number("leavesScale", height / 1350);
    _toggle.value = !isCarried && away >= 0.19;

    final t = isCalm ? 1.0 : ((_clock - _shownFrom) / 0.42).clamp(0.0, 1.0);
    final shown = t < 0.45 ? 0.0 : 1 - math.pow(1 - (t - 0.45) / 0.55, 2);
    _number("wall", shown.toDouble());
    if (style == CollageStyle.magnets) _number("light", shown.toDouble());

    _machine.advanceAndApply(isCalm ? 1 : seconds);
  }

  void paint(rive.Renderer renderer, Rect page) {
    renderer
      ..save()
      ..align(
        rive.Fit.fill,
        Alignment.center,
        rive.AABB.fromValues(page.left, page.top, page.right, page.bottom),
        rive.AABB.fromValues(0, 0, collageBoardWidth, artboard.height),
        1,
      );
    artboard
      ..advanceFrameId()
      ..draw(renderer);
    renderer.restore();
  }

  void _number(String name, double value) {
    (_numbers[name] ??= _data.number(name)!).value = value;
  }

  void _color(String name, Color value) {
    (_colors[name] ??= _data.color(name)!).value = value;
  }

  void _place(CollageScene scene) {
    switch (style) {
      case CollageStyle.magnets:
        for (var i = 0; i < 4; i++) {
          final name = "magnet${i + 1}";
          final magnet = i < scene.magnets.length ? scene.magnets[i] : null;
          _number("$name/show", magnet == null ? 0 : 1);
          if (magnet == null) continue;
          _number("$name/x", magnet.rect.center.dx);
          _number("$name/y", magnet.rect.center.dy);
          _number("$name/size", magnet.rect.width);
          _color("$name/color", magnet.color);
          _color("$name/rim", _rims[magnet.dome - 1]);
        }
      case CollageStyle.torn:
        _spot("daisy", scene.pieces.first);
      case CollageStyle.stamps:
        _spot("mark", scene.pieces.first);
      case CollageStyle.grain:
        _placePen(scene);
      case CollageStyle.none:
        break;
    }
  }

  void _spot(String name, Offset at) {
    _number("${name}X", at.dx);
    _number("${name}Y", at.dy);
  }

  void _placePen(CollageScene scene) {
    final Size(:width, :height) = scene.size;
    final u = width / 100;
    final bars = scene.bars!;
    final (:isRight, :high, :low) = collageGrainEnds(bars, scene.cells, width);
    final side = isRight ? 1.0 : -1.0;
    final isUp = bars.top < height / 2;
    final edge = isRight ? high.right : high.left;
    double far(double v) => isRight ? v : width - v;
    final bar = (bars.height - u * 2.6) / 3;
    _number("barsX", bars.left);
    _number("barsY", bars.top);
    _number("barWidth", bars.width);
    _number("barHeight", bar);
    _number("bar2Y", bar + u * 1.3);
    _number("bar3Y", 2 * (bar + u * 1.3));
    _spot(
      "zig",
      Offset(
        isRight ? bars.right - u * 9 : bars.left + u * 2,
        bars.bottom - u * 1.5,
      ),
    );
    _spot(
      "curl",
      Offset(
        far(
          low.left < width / 2
              ? low.left - u * 1.2
              : width - low.right - u * 1.2,
        ),
        math.min(low.top + u * 7, low.bottom - u * 23),
      ),
    );
    _number("curlMirror", side);
    _spot("star1", Offset(edge + side * u * 4.5, high.top - u));
    _spot(
      "star2",
      Offset(
        isRight ? high.left - u * 5 : high.right + u * 5,
        height * 0.1 + u * (isUp || scene.cells.length > 6 ? -4.5 : 0.6),
      ),
    );
    _spot("star3", Offset(far(u * 5), height * 0.5));
    _spot(
      "star4",
      Offset(
        isRight ? bars.right + u * 4 : bars.left - u * 4,
        bars.top + u * 2,
      ),
    );
    _spot(
      "star5",
      Offset(
        width / 2 + side * u * 3,
        isUp ? height * 0.93 : bars.bottom + u * 5,
      ),
    );
    _spot("ball", scene.pieces[0]);
    _spot("slice", scene.pieces[1]);
  }
}

const List<Color> _rims = [
  Color(0xFF3A0408),
  Color(0xFF0A1240),
  Color(0xF0702034),
  Color(0xC8806040),
];

double _stampPaper(double side) =>
    42.6 + 26.5 * (math.max(2, ((side + 50) / 27.4).round()) - 1);

final class CollageStage extends rive.BasicArtboardPainter {
  CollageStage(this._file, this._photos, this._onUp);

  static const double _longestFrame = 0.034;
  static const double _upTime = 0.12;

  final rive.File _file;
  final List<CollageBoardPhoto> Function(CollageScene scene) _photos;
  final VoidCallback _onUp;
  final Map<CollageStyle, CollageBoard?> _boards = {};

  CollageBoard? _board;
  CollageBoard? _last;
  double _blend = 1;
  bool _isNew = false;
  double _upIn = 0;
  CollageScene? _scene;
  String _sign = "";
  Size _page = Size.zero;
  bool _isFollowing = false;
  bool _isCalm = false;
  double _seconds = 0;

  late final rive.Artboard anyArtboard = _boardOf(
    CollageStyle.magnets,
  )!.artboard;

  CollageBoard? _boardOf(CollageStyle style) =>
      _boards.putIfAbsent(style, () => CollageBoard.of(_file, style));

  bool canDraw(CollageStyle style) => style.isLook && _boardOf(style) != null;

  bool holds(rive.RenderImage picture) =>
      _boards.values.any((board) => board?.holds(picture) ?? false);

  void show(
    CollageScene scene,
    String sign, {
    required bool isShown,
    required bool isFollowing,
    required bool isCalm,
  }) {
    final board = isShown ? _boardOf(scene.style) : null;
    if (board != _board) {
      if (_last != board) _last?.letGo();
      _last = board == null || isCalm ? null : _board;
      if (_last == null) _board?.letGo();
      _blend = _last == null ? 1 : 0;
      _isNew = true;
      _upIn = board == null ? 0 : _upTime;
      board?.reset();
    }
    _board = board;
    _scene = scene;
    _sign = sign;
    _isFollowing = isFollowing;
    _isCalm = isCalm;
    refresh();
  }

  void refresh() {
    _board?.touch();
    scheduleRepaint();
  }

  void resize(Size page) {
    if (page == _page) return;
    _page = page;
    refresh();
  }

  @override
  bool advance(double elapsedSeconds) {
    _seconds = math.min(elapsedSeconds, _longestFrame);
    return _last != null || _upIn > 0 || (_board?.isBusy ?? false);
  }

  @override
  void prepassCanvases() {}

  @override
  void paint(rive.Renderer renderer, Size size, double paintPixelRatio) {
    final scene = _scene;
    final board = _board;
    if (scene == null || board == null || _page.isEmpty) return;
    final page = Alignment.center.inscribe(_page, Offset.zero & size);
    void step(double seconds, {bool isCalm = false}) => board.step(
      height: collageBoardWidth * page.height / page.width,
      scene: scene,
      sign: _sign,
      photos: _photos(scene),
      seconds: seconds,
      isFollowing: _isFollowing,
      isCalm: isCalm || _isCalm,
    );
    if (_isNew) board.settle((seconds) => step(seconds, isCalm: true));
    _isNew = false;
    step(_seconds);
    _blend += _seconds / _blendTime;
    if (_upIn > 0) {
      _upIn -= _seconds;
      if (_upIn <= 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onUp());
      }
    }
    _seconds = 0;
    final last = _last;
    if (last != null && _blend < 1) {
      last.paint(renderer, page);
      renderer
        ..save()
        ..modulateOpacity(Curves.easeOut.transform(_blend));
      board.paint(renderer, page);
      renderer.restore();
      return;
    }
    last?.letGo();
    _last = null;
    board.paint(renderer, page);
  }

  @override
  void dispose() {
    for (final board in _boards.values) {
      board?.dispose();
    }
    _boards.clear();
    super.dispose();
  }
}

typedef CollagePiecePicture = ({
  rive.RenderImage picture,
  CollagePlacement placement,
});

Future<ui.Image> renderCollageBoard(
  CollageScene scene,
  Size size,
  List<CollagePiecePicture> pictures,
) async {
  final file = await CollageRive.load();
  final board = file == null ? null : CollageBoard.of(file, scene.style);
  if (board == null) throw StateError("No ${scene.style.name} in the file");
  final photos = [
    for (final (i, cell) in scene.cells.indexed)
      CollageBoardPhoto(
        key: i,
        cell: cell,
        picture: pictures[i].picture,
        placement: pictures[i].placement,
      ),
  ];
  final texture = rive.RiveNative.instance.makeRenderTexture();
  try {
    await texture.makeRenderTexture(size.width.round(), size.height.round());
    for (var i = 0; i < 3; i++) {
      board.step(
        height: scene.size.height,
        scene: scene,
        sign: "saved",
        photos: photos,
        seconds: 1,
        isCalm: true,
      );
    }
    if (!texture.clear(const Color(0x00000000))) {
      throw StateError("Could not start drawing the collage");
    }
    board.paint(texture.renderer, Offset.zero & size);
    if (!texture.flush(1)) throw StateError("Could not draw the collage");
    for (var tries = 0; tries < 60; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final image = await _pictureOf(texture, size);
      if (await _isDrawn(image)) return image;
      image.dispose();
    }
    throw StateError("The collage never came back");
  } finally {
    board.dispose();
    texture.dispose();
  }
}

Future<ui.Image> _pictureOf(rive.RenderTexture texture, Size size) async {
  final builder = ui.SceneBuilder()
    ..addTexture(texture.textureId, width: size.width, height: size.height);
  final scene = builder.build();
  try {
    return await scene.toImage(size.width.round(), size.height.round());
  } finally {
    scene.dispose();
  }
}

Future<bool> _isDrawn(ui.Image image) async {
  const side = 16;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    Offset.zero & Size.square(side.toDouble()),
    Paint(),
  );
  final drawing = recorder.endRecording();
  final small = await drawing.toImage(side, side);
  drawing.dispose();
  try {
    final pixels = await small.toByteData();
    if (pixels == null) return false;
    for (var i = 3; i < pixels.lengthInBytes; i += 4) {
      if (pixels.getUint8(i) < 250) return false;
    }
    return true;
  } finally {
    small.dispose();
  }
}
