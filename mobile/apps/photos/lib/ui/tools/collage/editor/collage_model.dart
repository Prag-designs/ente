import "dart:ui" as ui;

import "package:flutter/widgets.dart";

enum CollageShape {
  square(1, 1),
  portrait45(4, 5),
  story(9, 16);

  const CollageShape(this.w, this.h);

  final int w;
  final int h;

  double get ratio => w / h;
  String get label => "$w:$h";
}

@immutable
class CollageLayout {
  const CollageLayout(this.id, this.cells);

  factory CollageLayout.rows(String id, List<int> counts) {
    final rows = [
      for (final n in counts)
        if (n > 0) n,
    ];
    final cells = <Rect>[];
    final h = rows.isEmpty ? 0.0 : 1 / rows.length;
    for (var r = 0; r < rows.length; r++) {
      final w = 1 / rows[r];
      for (var c = 0; c < rows[r]; c++) {
        cells.add(Rect.fromLTWH(c * w, r * h, w, h));
      }
    }
    return CollageLayout(id, List.unmodifiable(cells));
  }

  factory CollageLayout.columns(String id, List<int> counts) => CollageLayout(
    id,
    List.unmodifiable([
      for (final cell in CollageLayout.rows(id, counts).cells)
        Rect.fromLTRB(cell.top, cell.left, cell.bottom, cell.right),
    ]),
  );

  factory CollageLayout.grid(
    String id,
    int cols,
    int rows,
    List<List<int>> tiles,
  ) {
    if (cols <= 0 || rows <= 0) return CollageLayout(id, const <Rect>[]);
    return CollageLayout(
      id,
      List.unmodifiable([
        for (final t in tiles)
          if (t.length >= 4)
            Rect.fromLTWH(t[0] / cols, t[1] / rows, t[2] / cols, t[3] / rows),
      ]),
    );
  }

  final String id;

  final List<Rect> cells;

  int get count => cells.length;

  static const String stripAcross = "strip:h";
  static const String stripDown = "strip:v";

  bool get isStrip => id == stripAcross || id == stripDown;
}

@immutable
class CollagePhoto {
  const CollagePhoto(
    this.key, {
    this.focus = const Offset(0.5, 0.5),
    this.zoom = 1,
    this.turns = 0,
    this.aspect,
  });

  final Object key;

  final Offset focus;

  final double zoom;

  final int turns;

  final double? aspect;

  static const double maxZoom = 4;

  static const double assumedAspect = 3 / 4;

  bool get isSideways => turns.isOdd;

  double get shape {
    final known = aspect;
    final upright = known != null && known > 0 && known.isFinite
        ? known
        : assumedAspect;
    return isSideways ? 1 / upright : upright;
  }

  CollagePhoto turned() =>
      copyWith(turns: turns + 1, focus: Offset(1 - focus.dy, focus.dx));

  CollagePhoto copyWith({
    Offset? focus,
    double? zoom,
    int? turns,
    double? aspect,
  }) => CollagePhoto(
    key,
    focus: focus ?? this.focus,
    zoom: zoom ?? this.zoom,
    turns: turns ?? this.turns,
    aspect: aspect ?? this.aspect,
  );
}

@immutable
class CollageFrame {
  const CollageFrame({
    this.outer = 20,
    this.inner = 20,
    this.corners = 0,
    this.color = const Color(0xFFFFFFFF),
  });

  final double outer;
  final double inner;
  final double corners;

  final Color color;

  static const double maxOuter = 0.08;
  static const double maxInner = 0.08;
  static const double maxCorners = 0.2;

  bool isSameAs(CollageFrame other) =>
      outer == other.outer &&
      inner == other.inner &&
      corners == other.corners &&
      color == other.color;

  CollageFrame copyWith({
    double? outer,
    double? inner,
    double? corners,
    Color? color,
  }) => CollageFrame(
    outer: outer ?? this.outer,
    inner: inner ?? this.inner,
    corners: corners ?? this.corners,
    color: color ?? this.color,
  );
}

const List<Color> collageColors = [
  Color(0xFFFFFFFF),
  Color(0xFF000000),
  Color(0xFFB5B5B5),
  Color(0xFFF2B3AD),
  Color(0xFFF5BD8E),
  Color(0xFFF7DC8A),
  Color(0xFFA9E58C),
  Color(0xFFB3D2FB),
  Color(0xFFA99AF5),
];

enum CollageStyle {
  none(),

  torn(
    isLook: true,
    frame: CollageFrame(outer: 38, inner: 0, color: Color(0xFF8AA0A4)),
  ),

  magnets(isLook: true, frame: CollageFrame(color: Color(0xFFF1B83E))),

  stamps(isLook: true, frame: CollageFrame(color: Color(0xFFB2BE94))),

  grain(isLook: true, frame: CollageFrame(color: Color(0xFFFFFEFA)));

  const CollageStyle({this.isLook = false, this.frame = const CollageFrame()});

  final bool isLook;

  bool get hasFrame => !isLook;

  final CollageFrame frame;
}

enum CollageFont { inter, outfit, gochiHand }

@immutable
class CollageWord {
  const CollageWord({
    required this.id,
    required this.text,
    this.font = CollageFont.inter,
    this.color = const Color(0xFFFFFFFF),
    this.isFilled = false,
    this.center = const Offset(0.5, 0.5),
    this.size = 0.062,
    this.angle = 0,
    this.isFreeAcross = false,
    this.isFreeDown = false,
    this.movedFrom,
  });

  final String id;

  final String text;
  final CollageFont font;
  final Color color;

  final bool isFilled;

  final Offset center;

  final double size;

  final double angle;

  final bool isFreeAcross;

  final bool isFreeDown;

  final CollageWord? movedFrom;

  CollageWord get home => movedFrom ?? this;

  static const double minSize = 0.022;
  static const double maxSize = 0.3;

  CollageWord copyWith({
    String? id,
    String? text,
    CollageFont? font,
    Color? color,
    bool? isFilled,
    Offset? center,
    double? size,
    double? angle,
    bool? isFreeAcross,
    bool? isFreeDown,
    CollageWord? movedFrom,
  }) => CollageWord(
    id: id ?? this.id,
    text: text ?? this.text,
    font: font ?? this.font,
    color: color ?? this.color,
    isFilled: isFilled ?? this.isFilled,
    center: center ?? this.center,
    size: size ?? this.size,
    angle: angle ?? this.angle,
    isFreeAcross: isFreeAcross ?? this.isFreeAcross,
    isFreeDown: isFreeDown ?? this.isFreeDown,
    movedFrom: movedFrom,
  );
}

typedef CollagePage = ({double ratio, double corner});

@immutable
class CollageState {
  const CollageState({
    required this.photos,
    required this.layout,
    this.shape = CollageShape.square,
    this.frame = const CollageFrame(),
    this.style = CollageStyle.none,
    this.flip = 0,
    this.words = const [],
    this.wordsPage,
  });

  final List<CollagePhoto> photos;

  final CollageLayout layout;

  final CollageShape shape;
  final CollageFrame frame;
  final CollageStyle style;

  final int flip;

  final List<CollageWord> words;

  final CollagePage? wordsPage;

  bool get hasSpacing => style != CollageStyle.torn || photos.length > 2;

  bool get isStrip => !style.isLook && layout.isStrip;

  double get ratio {
    if (!isStrip) return shape.ratio;
    final n = photos.length;
    final a = CollageFrame.maxOuter * frame.outer.clamp(0, 100) / 100;
    final b = CollageFrame.maxInner * frame.inner.clamp(0, 100) / 100;
    final long = n * (1 - 2 * a) + 2 * a + (n - 1) * b;
    return layout.id == CollageLayout.stripAcross ? long : 1 / long;
  }

  CollageState copyWith({
    List<CollagePhoto>? photos,
    CollageLayout? layout,
    CollageShape? shape,
    CollageFrame? frame,
    CollageStyle? style,
    int? flip,
    List<CollageWord>? words,
    CollagePage? wordsPage,
  }) => CollageState(
    photos: photos ?? this.photos,
    layout: layout ?? this.layout,
    shape: shape ?? this.shape,
    frame: frame ?? this.frame,
    style: style ?? this.style,
    flip: flip ?? this.flip,
    words: words ?? this.words,
    wordsPage: wordsPage ?? this.wordsPage,
  );
}

abstract class CollagePhotoSource {
  Stream<ImageProvider> preview(Object key, {required int longSide});

  double? aspectOf(Object key) => null;

  Future<ui.Image> original(Object key, {required int maxSide});
}
