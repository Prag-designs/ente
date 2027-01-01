import "dart:math" as math;

import "package:collection/collection.dart";
import "package:flutter/foundation.dart";
import "package:flutter/painting.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_words.dart";

enum CollageMat { none, wide, tall, square, round, stamp }

@immutable
class CollageCell {
  const CollageCell(
    this.rect, {
    this.corners = BorderRadius.zero,
    this.angle = 0,
    this.mat = CollageMat.none,
    this.matPad = 0,
    this.isPage = false,
  });

  final Rect rect;
  final BorderRadius corners;

  final double angle;
  final CollageMat mat;

  final double matPad;

  final bool isPage;

  CollageCell moved(Rect to, double unit) => CollageCell(
    Rect.fromLTWH(
      to.left * unit,
      to.top * unit,
      to.width * unit,
      to.height * unit,
    ),
    corners: corners * unit,
    angle: angle,
    mat: mat,
    matPad: matPad * unit,
    isPage: isPage,
  );
}

@immutable
class CollageMagnet {
  const CollageMagnet(this.rect, this.color, this.dome);

  final Rect rect;
  final Color color;
  final int dome;
}

@immutable
class CollageScene {
  const CollageScene({
    required this.size,
    required this.style,
    required this.frame,
    required this.radius,
    required this.cells,
    this.magnets = const [],
    this.bars,
    this.pieces = const [],
    this.words = const [],
  });

  final Size size;
  final CollageStyle style;
  final CollageFrame frame;

  final double radius;

  final List<CollageCell> cells;
  final List<CollageMagnet> magnets;

  final Rect? bars;
  final List<Offset> pieces;

  final List<CollageWord> words;
}

CollageScene collageSceneOf(CollageState state, Size size) {
  final CollageState(:style, :frame) = state;
  final corner = collageCornerPart(state);
  final corners = collageCellCorners(state, size);
  final plan = style.isLook
      ? collageLookPlan(
          style,
          state.photos.length,
          size,
          state.flip,
          frame: frame,
        )
      : CollageLookPlan([
          for (final (i, rect) in collageCellRects(state, size).indexed)
            CollageCell(rect, corners: corners[i]),
        ]);
  return CollageScene(
    size: size,
    style: style,
    frame: frame,
    radius: style.isLook ? 0 : collageFrameLines(state, size).canvasRadius,
    cells: plan.cells,
    magnets: plan.magnets,
    bars: plan.bars,
    pieces: switch (style) {
      CollageStyle.torn => _tornPieces(plan, size),
      CollageStyle.stamps => _stampsPieces(plan),
      CollageStyle.grain => _grainPieces(plan, size),
      _ => const [],
    },
    words: [
      for (final word in state.words)
        collageFittedWord(word, size, corner: corner),
    ],
  );
}

List<Offset> _tornPieces(CollageLookPlan plan, Size size) {
  if (plan.cells.length < 2) return const [];
  final print = plan.cells[1].rect;
  return [
    Offset(print.left - size.width / 200, print.top + print.height * 0.7),
  ];
}

List<Offset> _stampsPieces(CollageLookPlan plan) {
  final ring = plan.postmark;
  if (ring == null) return const [];
  final away = ring.width * 84 / 132;
  return [ring.center + Offset.fromDirection(-14 * math.pi / 180, away)];
}

List<Offset> _grainPieces(CollageLookPlan plan, Size size) {
  final bars = plan.bars;
  if (bars == null || plan.cells.isEmpty) return const [];
  final u = size.width / 100;
  final width = size.width;
  final (:isRight, :high, :low) = collageGrainEnds(bars, plan.cells, width);
  final ballX = isRight ? high.right + u * 7 : high.left - u * 7;
  return [
    Offset(
      ballX.clamp(u * 8, width - u * 8),
      high.top + math.min(high.height * 0.5, u * 17),
    ),
    Offset(
      low.left < width / 2 ? low.left + u * 1.5 : low.right - u * 1.5,
      low.bottom - u * 4,
    ),
  ];
}

({bool isRight, Rect high, Rect low}) collageGrainEnds(
  Rect bars,
  List<CollageCell> cells,
  double width,
) {
  final isRight = bars.left > width * 0.4;
  Rect? high;
  var low = cells.first.rect;
  for (final CollageCell(rect: r) in cells) {
    final isBeside = isRight ? r.left > width * 0.45 : r.right < width * 0.55;
    if (isBeside && (high == null || r.top < high.top)) high = r;
    final isAcross = isRight
        ? r.left < low.left + 1 || r.right < width * 0.52
        : r.right > width * 0.52;
    if (isAcross && r.bottom > low.bottom) low = r;
  }
  return (isRight: isRight, high: high ?? cells.first.rect, low: low);
}

class CollageLookPlan {
  const CollageLookPlan(
    this.cells, {
    this.magnets = const [],
    this.bars,
    this.postmark,
  });

  final List<CollageCell> cells;
  final List<CollageMagnet> magnets;
  final Rect? bars;

  final Rect? postmark;
}

CollageLookPlan collageLookPlan(
  CollageStyle style,
  int count,
  Size size,
  int flip, {
  CollageFrame? frame,
}) {
  assert(style.isLook);
  final own = style.hasFrame ? frame ?? style.frame : style.frame;
  final key = (
    (style, count, size, flip & 3),
    (own.outer, own.inner, own.corners),
  );
  final last = _last;
  if (last != null && last.$1 == key) return last.$2;
  final plan = _planOf(_boxesOf(style, count, size, flip, own));
  _last = (key, plan);
  return plan;
}

(((CollageStyle, int, Size, int), (double, double, double)), CollageLookPlan)?
_last;

List<int> collageFlipsFor(CollageStyle style, int count, CollageShape shape) {
  final size = Size(300, 300 / shape.ratio);
  final seen = <String>{};
  return [
    for (var flip = 0; flip < 4; flip++)
      if (seen.add(_roughly(_boxesOf(style, count, size, flip, style.frame))))
        flip,
  ];
}

String _roughly(List<_Box> boxes) {
  final places = [
    for (final b in boxes)
      [b.x, b.y, b.w, b.h].map((v) => _round(v / 9).toInt()).join(","),
  ]..sort();
  return places.join("|");
}

List<CollagePhoto> collageSeated(CollageState state) {
  final photos = [...state.photos];
  final size = Size(360, 360 / state.shape.ratio);
  final shapes = [
    for (final b in _boxesOf(
      state.style,
      photos.length,
      size,
      state.flip,
      state.style.frame,
    ))
      if (b.kind == _Kind.photo) b.w / b.h,
  ];
  if (shapes.length != photos.length) return photos;

  double cost(CollagePhoto photo, double box) =>
      math.pow(math.log(photo.shape / box).abs(), 1.5).toDouble();

  final from = state.style == CollageStyle.torn ? 1 : 0;
  var isSettled = false;
  for (var i = 0; !isSettled && i < 20; i++) {
    isSettled = true;
    for (var a = from; a < photos.length; a++) {
      for (var b = a + 1; b < photos.length; b++) {
        final traded = cost(photos[a], shapes[b]) + cost(photos[b], shapes[a]);
        final kept = cost(photos[a], shapes[a]) + cost(photos[b], shapes[b]);
        if (traded < kept - 1e-6) {
          final photo = photos[a];
          photos[a] = photos[b];
          photos[b] = photo;
          isSettled = false;
        }
      }
    }
  }
  return photos;
}

enum _Kind { photo, magnet, bars, postmark }

class _Box {
  const _Box(
    this.x,
    this.y,
    this.w,
    this.h, {
    this.angle = 0,
    this.radius = 0,
    this.mat = CollageMat.none,
    this.pad = 0,
    this.isPage = false,
    this.kind = _Kind.photo,
    this.color = const Color(0x00000000),
    this.dome = 0,
  });

  final double x;
  final double y;
  final double w;
  final double h;
  final double angle;
  final double radius;
  final CollageMat mat;
  final double pad;
  final bool isPage;
  final _Kind kind;
  final Color color;
  final int dome;

  double get right => x + w;
  double get bottom => y + h;
  Rect get rect => Rect.fromLTWH(x, y, w, h);

  _Box flipped(Size size, int flip) {
    final isAcross = flip & 1 != 0;
    final isDown = flip & 2 != 0;
    return _Box(
      isAcross ? size.width - x - w : x,
      isDown ? size.height - y - h : y,
      w,
      h,
      angle: isAcross == isDown ? angle : -angle,
      radius: radius,
      mat: mat,
      pad: pad,
      isPage: isPage,
      kind: kind,
      color: color,
      dome: dome,
    );
  }
}

List<_Box> _boxesOf(
  CollageStyle style,
  int count,
  Size size,
  int flip,
  CollageFrame frame,
) {
  if (count < 2 || count > 9 || !size.isFinite || size.isEmpty) return const [];
  final boxes = switch (style) {
    CollageStyle.torn => _torn(count, size.width, size.height, frame),
    CollageStyle.stamps => _stamps(count, size.width, size.height),
    CollageStyle.magnets => _magnets(count, size.width, size.height),
    CollageStyle.grain => _grain(count, size.width, size.height),
    CollageStyle.none => const <_Box>[],
  };
  return [for (final b in boxes) b.flipped(size, flip)];
}

CollageLookPlan _planOf(List<_Box> boxes) {
  Iterable<_Box> all(_Kind kind) => boxes.where((b) => b.kind == kind);
  return CollageLookPlan(
    List.unmodifiable([
      for (final b in all(_Kind.photo))
        CollageCell(
          b.rect,
          corners: BorderRadius.circular(b.radius),
          angle: b.angle,
          mat: b.mat,
          matPad: b.pad,
          isPage: b.isPage,
        ),
    ]),
    magnets: List.unmodifiable([
      for (final b in all(_Kind.magnet)) CollageMagnet(b.rect, b.color, b.dome),
    ]),
    bars: all(_Kind.bars).firstOrNull?.rect,
    postmark: all(_Kind.postmark).firstOrNull?.rect,
  );
}

double _round(double v) => (v + 0.5).floorToDouble();

double _twoDecimals(double v) => _round(v * 100) / 100;

double _within(double v, double least, double most) =>
    math.min(math.max(v, least), most);

const Map<int, List<int>> _shortRows = {
  1: [1],
  2: [1, 1],
  3: [1, 2],
  4: [2, 2],
  5: [2, 1, 2],
  6: [2, 2, 2],
  7: [2, 3, 2],
  8: [3, 2, 3],
};

const Map<int, List<int>> _squareRows = {
  5: [2, 3],
  6: [3, 3],
};

const Map<int, List<int>> _longRows = {
  1: [1],
  2: [1, 1],
  3: [1, 1, 1],
  4: [1, 2, 1],
  5: [2, 1, 2],
  6: [2, 2, 2],
  7: [2, 1, 2, 2],
  8: [2, 2, 2, 2],
};

const List<List<double>> _splitsOfTwo = [
  [0.62, 0.38],
  [0.32, 0.68],
  [0.66, 0.34],
  [0.4, 0.6],
  [0.58, 0.42],
];
const List<List<double>> _splitsOfThree = [
  [0.3, 0.42, 0.28],
  [0.4, 0.27, 0.33],
  [0.27, 0.33, 0.4],
];

List<double> _split(int row, int count) => switch (count) {
  1 => const [1],
  2 => _splitsOfTwo[row % 5],
  _ => _splitsOfThree[row % 3],
};

typedef _RowBox = ({
  double x,
  double y,
  double w,
  double h,
  int row,
  int column,
  int of,
});

List<_RowBox> _rowBoxes(
  Rect region,
  List<int> counts,
  List<double> tall,
  double gap,
) {
  final sum = tall.sum;
  final high = region.height - gap * (counts.length - 1);
  final boxes = <_RowBox>[];
  var y = region.top;
  for (var row = 0; row < counts.length; row++) {
    final h = high * tall[row] / sum;
    final parts = _split(row, counts[row]);
    var x = region.left;
    for (var column = 0; column < parts.length; column++) {
      final w = (region.width - gap * (counts[row] - 1)) * parts[column];
      boxes.add((
        x: x,
        y: y,
        w: w,
        h: h,
        row: row,
        column: column,
        of: counts[row],
      ));
      x += w + gap;
    }
    y += h + gap;
  }
  return boxes;
}

double _slider(double v) => v.isNaN ? 0 : _within(v, 0, 100);

List<_Box> _torn(int count, double width, double height, CollageFrame frame) {
  final prints = count - 1;
  final isLong = height / width > 1.5;
  final u = width / 100;
  final paper = u * 3.1;
  final border = paper * _slider(frame.outer) / 50;
  final thickness = border / paper;
  final apart = paper * (0.35 * math.max(0, 1 - thickness) - 0.25 * thickness);
  final spread = paper * 3 * _slider(frame.inner) / 100;
  final roundness =
      math.min(width, height) *
      CollageFrame.maxCorners *
      _slider(frame.corners) /
      100;
  final counts = isLong
      ? _longRows[prints]!
      : (height / width < 1.1 ? _squareRows[prints] : null) ??
            _shortRows[prints]!;
  final region = Rect.fromLTWH(
    u * 10,
    height * (isLong ? 0.1 : 0.085),
    u * 80,
    height * (isLong ? 0.8 : 0.83),
  ).inflate(paper - border);
  final list = _rowBoxes(region, counts, [
    for (var i = 0; i < counts.length; i++) const [1.06, 1.0, 0.94][i % 3],
  ], 2 * border + apart + spread);
  final ringRow = prints >= 3 ? counts.lastIndexOf(2) : -1;

  final drawn = CollageStyle.torn.frame;
  final isDrawn = frame.outer == drawn.outer && frame.inner == drawn.inner;
  final asDrawn = isDrawn ? null : _torn(count, width, height, drawn);

  final boxes = [_Box(0, 0, width, height, isPage: true)];
  for (var i = 0; i < list.length; i++) {
    final b = list[i];
    var (:x, :y, :w, :h, row: _, column: _, of: _) = b;
    var angle = const [-1.2, 1.4, -0.9, 1.1, -1.5][i % 5];
    var radius = u * 0.3 + roundness;
    var isRound = false;
    if (b.of == 1) {
      w = math.min(region.width * (prints == 1 ? 0.94 : 0.78), b.h * 1.55);
      h = math.min(b.h, w * 1.25);
      y += (b.h - h) / 2;
      final isLeft = b.row % 2 == (prints == 3 || prints == 2 ? 1 : 0);
      x = prints == 1
          ? (width - w) / 2
          : isLeft
          ? region.left
          : region.left + region.width - w;
    } else {
      if (b.h > b.w * 1.4) {
        h = b.w * 1.4;
        y += (b.h - h) * (b.column.isOdd ? 0.78 : 0.22);
      }
      if (b.w > b.h * 1.6) {
        w = b.h * 1.6;
        if (b.column > 0) x += b.w - w;
      }
      final isSmall =
          b.of == 2 && list.every((o) => o.row != b.row || o.w >= b.w);
      if (b.row == ringRow && isSmall) {
        final d = math.min(b.w * 1.06, b.h);
        x += (b.w - d) / 2;
        y = b.y + (b.h - d) * 0.42;
        w = h = radius = d;
        angle = 0;
        isRound = true;
      }
    }
    boxes.add(
      _Box(
        x,
        y,
        w,
        h,
        angle: angle,
        radius: radius,
        mat: border == 0
            ? CollageMat.none
            : isRound
            ? CollageMat.round
            : asDrawn != null
            ? asDrawn[i + 1].mat
            : w / h > 1.18
            ? CollageMat.wide
            : w / h < 0.86
            ? CollageMat.tall
            : CollageMat.square,
        pad: math.min(border, math.min(w, h) * 0.1 * math.max(1, thickness)),
      ),
    );
  }
  return boxes;
}

const double _tooth = 27.4;

const int _teethAcross = 36;
const List<int> _teethDown = [36, 46, 67];

const double _sheetRoom = 84;
const double _stampPad = 25;
const double _stampInset = _stampPad + 1;

const double _ringRadius = 66;

typedef _StampSheet = ({Offset mark, List<(int, int, int, int, int)> stamps});

const Map<int, List<_StampSheet>> _stampSheets = {
  2: [
    (mark: Offset(16.5, 26), stamps: [(20, 6, 16, 30, 1), (0, 0, 20, 30, -1)]),
    (mark: Offset(22, 26), stamps: [(9, 26, 27, 20, 1), (0, 0, 29, 26, -1)]),
    (mark: Offset(22, 36), stamps: [(6, 36, 30, 31, 1), (0, 0, 30, 36, -1)]),
  ],
  3: [
    (
      mark: Offset(18, 19),
      stamps: [(21, 0, 15, 19, 1), (21, 19, 15, 17, -1), (0, 0, 21, 36, -1)],
    ),
    (
      mark: Offset(17, 25),
      stamps: [(0, 25, 17, 21, 1), (17, 25, 19, 21, -1), (0, 0, 36, 25, -1)],
    ),
    (
      mark: Offset(15, 27),
      stamps: [(0, 45, 28, 22, -1), (8, 27, 28, 18, 1), (0, 0, 30, 27, -1)],
    ),
  ],
  4: [
    (
      mark: Offset(17, 20),
      stamps: [
        (21, 0, 15, 17, 1),
        (0, 21, 21, 15, 1),
        (21, 17, 15, 19, -1),
        (0, 0, 21, 21, -1),
      ],
    ),
    (
      mark: Offset(15, 23.5),
      stamps: [
        (0, 0, 15, 20, -1),
        (0, 20, 15, 26, 1),
        (15, 27, 21, 19, -1),
        (15, 0, 21, 27, 1),
      ],
    ),
    (
      mark: Offset(17, 27),
      stamps: [
        (0, 27, 20, 22, 1),
        (20, 27, 16, 22, -1),
        (0, 49, 36, 18, -1),
        (0, 0, 36, 27, -1),
      ],
    ),
  ],
  5: [
    (
      mark: Offset(17, 21.5),
      stamps: [
        (21, 0, 15, 14, 1),
        (0, 22, 11, 14, 1),
        (11, 22, 10, 14, -1),
        (21, 14, 15, 22, -1),
        (0, 0, 21, 22, -1),
      ],
    ),
    (
      mark: Offset(18.5, 28),
      stamps: [
        (22, 0, 14, 17, 1),
        (22, 17, 14, 13, -1),
        (0, 28, 22, 18, 1),
        (22, 30, 14, 16, 1),
        (0, 0, 22, 28, -1),
      ],
    ),
    (
      mark: Offset(15, 28),
      stamps: [
        (0, 28, 15, 21, 1),
        (0, 49, 15, 18, -1),
        (15, 52, 21, 15, 1),
        (15, 28, 21, 24, -1),
        (0, 0, 36, 28, -1),
      ],
    ),
  ],
  6: [
    (
      mark: Offset(16, 20.5),
      stamps: [
        (20, 0, 16, 11, 1),
        (20, 11, 16, 13, -1),
        (20, 24, 16, 12, 1),
        (0, 21, 11, 15, 1),
        (11, 21, 9, 15, -1),
        (0, 0, 20, 21, -1),
      ],
    ),
    (
      mark: Offset(18.7, 22.6),
      stamps: [
        (22, 0, 14, 21, 1),
        (0, 23, 11, 12, -1),
        (11, 23, 11, 12, 1),
        (0, 35, 22, 11, 1),
        (22, 21, 14, 25, -1),
        (0, 0, 22, 23, -1),
      ],
    ),
    (
      mark: Offset(18.7, 28),
      stamps: [
        (22, 0, 14, 15, 1),
        (22, 15, 14, 13, -1),
        (0, 28, 16, 20, 1),
        (0, 48, 36, 19, 1),
        (16, 28, 20, 20, -1),
        (0, 0, 22, 28, -1),
      ],
    ),
  ],
  7: [
    (
      mark: Offset(15, 21.5),
      stamps: [
        (18, 0, 18, 11, 1),
        (18, 11, 9, 13, -1),
        (27, 11, 9, 13, 1),
        (0, 22, 9, 14, 1),
        (9, 22, 9, 14, -1),
        (18, 24, 18, 12, -1),
        (0, 0, 18, 22, -1),
      ],
    ),
    (
      mark: Offset(18.7, 22.6),
      stamps: [
        (22, 17, 14, 13, 1),
        (22, 0, 14, 17, 1),
        (0, 23, 11, 12, -1),
        (11, 23, 11, 12, 1),
        (0, 35, 22, 11, 1),
        (22, 30, 14, 16, -1),
        (0, 0, 22, 23, -1),
      ],
    ),
    (
      mark: Offset(18.7, 28),
      stamps: [
        (22, 0, 14, 15, 1),
        (22, 15, 14, 13, -1),
        (0, 28, 15, 19, 1),
        (15, 28, 21, 19, -1),
        (0, 47, 20, 20, -1),
        (20, 47, 16, 20, 1),
        (0, 0, 22, 28, -1),
      ],
    ),
  ],
  8: [
    (
      mark: Offset(15, 21.5),
      stamps: [
        (18, 0, 9, 12, 1),
        (27, 0, 9, 12, -1),
        (18, 12, 18, 11, -1),
        (18, 23, 9, 13, 1),
        (27, 23, 9, 13, -1),
        (0, 22, 9, 14, 1),
        (9, 22, 9, 14, -1),
        (0, 0, 18, 22, -1),
      ],
    ),
    (
      mark: Offset(18.7, 22.6),
      stamps: [
        (22, 0, 14, 12, 1),
        (22, 12, 14, 14, -1),
        (22, 26, 14, 11, 1),
        (22, 37, 14, 9, -1),
        (0, 23, 11, 12, -1),
        (11, 23, 11, 12, 1),
        (0, 35, 22, 11, 1),
        (0, 0, 22, 23, -1),
      ],
    ),
    (
      mark: Offset(18.7, 28),
      stamps: [
        (22, 0, 14, 15, 1),
        (22, 15, 14, 13, -1),
        (0, 28, 14, 19, 1),
        (14, 28, 22, 19, -1),
        (21, 47, 15, 10, 1),
        (21, 57, 15, 10, -1),
        (0, 47, 21, 20, -1),
        (0, 0, 22, 28, -1),
      ],
    ),
  ],
  9: [
    (
      mark: Offset(15, 18.5),
      stamps: [
        (18, 0, 9, 12, 1),
        (27, 0, 9, 12, -1),
        (18, 12, 18, 11, -1),
        (18, 23, 9, 13, 1),
        (27, 23, 9, 13, -1),
        (0, 19, 9, 9, 1),
        (0, 28, 9, 8, -1),
        (9, 19, 9, 17, 1),
        (0, 0, 18, 19, -1),
      ],
    ),
    (
      mark: Offset(18.7, 22.6),
      stamps: [
        (22, 0, 14, 12, 1),
        (22, 12, 14, 14, -1),
        (22, 26, 14, 11, 1),
        (22, 37, 14, 9, -1),
        (0, 23, 10, 12, -1),
        (10, 23, 12, 12, 1),
        (0, 35, 13, 11, 1),
        (13, 35, 9, 11, -1),
        (0, 0, 22, 23, -1),
      ],
    ),
    (
      mark: Offset(18.7, 28),
      stamps: [
        (22, 0, 14, 15, 1),
        (22, 15, 14, 13, -1),
        (0, 28, 14, 10, 1),
        (0, 38, 14, 9, -1),
        (14, 28, 22, 19, -1),
        (21, 47, 15, 10, 1),
        (21, 57, 15, 10, -1),
        (0, 47, 21, 20, 1),
        (0, 0, 22, 28, -1),
      ],
    ),
  ],
};

List<_Box> _stamps(int count, double width, double height) {
  final u = width / 1080;
  final tall = height / width;
  final page = tall < 1.1
      ? 0
      : tall < 1.3
      ? 1
      : 2;
  final (:mark, :stamps) = _stampSheets[count]![page];
  final down = _teethDown[page];
  final dx = _tooth * u;
  final dy = math.max(0.0, math.min(dx, (height - _sheetRoom * u) / down));
  final left = (width - _teethAcross * dx) / 2;
  final top = (height - down * dy) / 2;
  final inset = _stampInset * u;
  final ring = _ringRadius * u;
  return [
    for (final (column, row, across, high, lean) in stamps)
      _Box(
        left + (column + 0.5) * dx + inset,
        top + (row + 0.5) * dy + inset,
        math.max(0, (across - 1) * dx - 2 * inset),
        math.max(0, (high - 1) * dy - 2 * inset),
        angle: lean * math.min(1.1, 475 / (math.max(across, high) * _tooth)),
        mat: CollageMat.stamp,
        pad: _stampPad * u,
      ),
    _Box(
      left + mark.dx * dx - ring,
      top + mark.dy * dy - ring,
      2 * ring,
      2 * ring,
      kind: _Kind.postmark,
    ),
  ];
}

const Map<int, List<List<List<double>>>> _wall = {
  2: [
    [
      [0, 0, 52, 88],
      [52, 12, 100, 100],
    ],
    [
      [0, 0, 92, 50],
      [8, 50, 100, 100],
    ],
  ],
  3: [
    [
      [0, 0, 58, 97],
      [58, 5, 100, 46],
      [58, 46, 100, 100],
    ],
    [
      [0, 0, 100, 46],
      [0, 46, 47, 96],
      [47, 46, 100, 100],
    ],
  ],
  4: [
    [
      [0, 0, 56.4, 43.75],
      [56.4, 3.9, 100, 51.4],
      [0, 43.75, 48, 97.7],
      [48, 51.4, 100, 100],
    ],
    [
      [0, 0, 57, 43],
      [57, 4, 100, 50],
      [0, 43, 47, 97],
      [47, 50, 100, 100],
    ],
  ],
  5: [
    [
      [0, 0, 57, 52],
      [57, 5, 100, 35],
      [57, 35, 100, 62],
      [0, 52, 50, 97],
      [50, 62, 100, 100],
    ],
    [
      [0, 0, 57, 44],
      [57, 3, 100, 28],
      [57, 28, 100, 54],
      [0, 44, 50, 97],
      [50, 54, 100, 100],
    ],
  ],
  6: [
    [
      [0, 0, 62, 58],
      [62, 4, 100, 31],
      [62, 31, 100, 61],
      [0, 58, 34, 97],
      [34, 58, 62, 100],
      [62, 61, 100, 98],
    ],
    [
      [0, 0, 57, 36],
      [57, 3, 100, 38],
      [0, 36, 48, 65],
      [48, 38, 100, 61],
      [0, 65, 54, 97],
      [54, 61, 100, 100],
    ],
  ],
  7: [
    [
      [0, 0, 58, 50],
      [58, 4, 100, 29],
      [58, 29, 100, 54],
      [0, 50, 30, 97],
      [30, 50, 58, 75],
      [30, 75, 58, 100],
      [58, 54, 100, 97],
    ],
    [
      [0, 0, 60, 36],
      [60, 3, 100, 20],
      [60, 20, 100, 39],
      [0, 36, 42, 61],
      [42, 39, 100, 66],
      [0, 61, 42, 97],
      [42, 66, 100, 100],
    ],
  ],
  8: [
    [
      [0, 0, 62, 50],
      [62, 3, 100, 27],
      [62, 27, 100, 52],
      [0, 50, 31, 73],
      [0, 73, 31, 97],
      [31, 52, 66, 100],
      [66, 52, 100, 75],
      [66, 75, 100, 98],
    ],
    [
      [0, 0, 60, 34],
      [60, 3, 100, 19],
      [60, 19, 100, 38],
      [0, 34, 40, 51],
      [0, 51, 40, 70],
      [40, 38, 100, 70],
      [0, 70, 54, 97],
      [54, 70, 100, 100],
    ],
  ],
  9: [
    [
      [0, 0, 56, 46],
      [56, 3, 79, 27],
      [79, 0, 100, 27],
      [56, 27, 100, 50],
      [0, 46, 29, 71],
      [0, 71, 29, 97],
      [29, 50, 68, 100],
      [68, 50, 100, 75],
      [68, 75, 100, 97],
    ],
    [
      [0, 0, 60, 33],
      [60, 3, 100, 19],
      [60, 19, 100, 37],
      [0, 33, 38, 50],
      [0, 50, 38, 68],
      [38, 37, 100, 68],
      [0, 68, 34, 97],
      [34, 68, 66, 100],
      [66, 68, 100, 96],
    ],
  ],
};

const List<double> _leans = [-1.3, 1.5, 1.2, -1.1, 1.3, -1.2, 1.1, -1.4, 1.2];

List<_Box> _magnets(int count, double width, double height) {
  final u = width / 1080;
  final all = Rect.fromLTWH(0, 0, width, height).deflate(58 * u);
  final gap = 12 * u;
  final places = _wall[count]![height / width > 1.5 ? 1 : 0];
  final prints = <_Box>[];
  for (var i = 0; i < places.length; i++) {
    final [left, top, right, bottom] = places[i];
    final x0 = all.left + all.width * left / 100 + (left > 0 ? gap : 0);
    final x1 = all.left + all.width * right / 100 - (right < 100 ? gap : 0);
    final y0 = all.top + all.height * top / 100 + (top > 0 ? gap : 0);
    final y1 = all.top + all.height * bottom / 100 - (bottom < 100 ? gap : 0);
    final w = x1 - x0;
    final h = y1 - y0;
    final most = math.asin(7 * u / (math.max(w, h) / 2)) * 180 / math.pi;
    prints.add(
      _Box(
        x0,
        y0,
        w,
        h,
        angle: _twoDecimals(_within(_leans[i], -most, most)),
        radius: math.min(30 * u, math.min(w, h) * 0.1),
      ),
    );
  }
  return [...prints, ..._magnetsOn(prints, all, u)];
}

const List<double> _magnetSizes = [150, 132, 115, 100, 86, 74, 64];

typedef _Spot = Offset Function(double size);

double _hidden(List<_Box> prints, Offset at, double d) {
  var most = double.negativeInfinity;
  for (final c in prints) {
    var hit = 0;
    var all = 0;
    for (var i = -5.5; i < 6; i++) {
      for (var j = -5.5; j < 6; j++) {
        if (i * i + j * j > 36) continue;
        all++;
        final x = at.dx + i * d / 12;
        final y = at.dy + j * d / 12;
        if (x > c.x && x < c.right && y > c.y && y < c.bottom) hit++;
      }
    }
    most = math.max(most, hit / all * math.pi * d * d / 4 / (c.w * c.h));
  }
  return most;
}

List<_Box> _magnetsOn(List<_Box> prints, Rect all, double u) {
  final near = 60 * u;
  final right = all.left + all.width;
  final bottom = all.top + all.height;
  final magnets = <_Box>[];

  double fits(double most, _Spot spot) => _magnetSizes.firstWhere(
    (s) => s <= most && _hidden(prints, spot(s), s * u) <= 0.038,
    orElse: () => _magnetSizes.last,
  );

  void put(_Spot spot, double s, Color color, int dome) {
    final at = spot(s);
    final d = s * u;
    for (final m in magnets) {
      final dx = m.x + m.w / 2 - at.dx;
      final dy = m.y + m.h / 2 - at.dy;
      if (math.sqrt(dx * dx + dy * dy) <= (m.w + d) / 2 + 60 * u) return;
    }
    magnets.add(
      _Box(
        at.dx - d / 2,
        at.dy - d / 2,
        d,
        d,
        kind: _Kind.magnet,
        color: color,
        dome: dome,
      ),
    );
  }

  final ends = <Offset>[];
  final tops = <Offset>[];
  final sides = <Offset>[];
  for (final a in prints) {
    for (final b in prints) {
      final dx = b.x - a.x - a.w;
      final dy = b.y - a.y - a.h;
      if (dx > 0 && dx < 30 * u) {
        final start = math.max(a.y, b.y);
        final end = math.min(a.bottom, b.bottom);
        final x = a.x + a.w + dx / 2;
        if (end - start > 40 * u) {
          (start < all.top + 90 * u ? tops : ends).add(Offset(x, start));
          if (end < bottom - 90 * u) ends.add(Offset(x, end));
        }
      }
      if (dy > 0 && dy < 30 * u) {
        final start = math.max(a.x, b.x);
        final end = math.min(a.right, b.right);
        final y = a.y + a.h + dy / 2;
        if (end - start > 40 * u) {
          if (start > all.left + near) ends.add(Offset(start, y));
          (end < right - near ? ends : sides).add(Offset(end, y));
        }
      }
    }
  }

  if (prints.length > 2 && ends.isNotEmpty) {
    final lead = prints.map((c) => c.w * c.h).reduce(math.max);
    bool isOnHead(_Box c, Offset at, double r) {
      final dx = (at.dx - c.x - c.w / 2).abs();
      final dy = (at.dy - c.y - c.h / 2).abs();
      return c.w * c.h < lead * 0.7 &&
          dx < c.w / 2 + r * 0.6 &&
          dy < c.h / 2 + r * 0.6 &&
          math.min(dx / c.w, dy / c.h) < 0.24;
    }

    final joints = [
      for (final m in ends)
        () {
          final group = ends.where((p) => (p - m).distance < 135 * u);
          final xs = group.map((p) => p.dx);
          final ys = group.map((p) => p.dy);
          final at = Offset(
            (xs.reduce(math.min) + xs.reduce(math.max)) / 2 - 10 * u,
            (ys.reduce(math.min) + ys.reduce(math.max)) / 2 + 5 * u,
          );
          final s = fits(150, (_) => at);
          final heads = prints.where((c) => isOnHead(c, at, s * u / 2)).length;
          final off = Offset(
            at.dx - all.left - all.width * 0.5,
            at.dy - all.top - all.height * 0.5,
          );
          return (
            at: at,
            size: s,
            far: off.distance + (150 - s) * 3 * u + 260 * u * heads,
          );
        }(),
    ];
    final joint = minBy(joints, (j) => j.far)!;
    put((_) => joint.at, joint.size, const Color(0xFF1F57B8), 2);
  }

  final first = prints.first;
  final seam = minBy(tops, (p) => (p.dx - all.left - all.width * 0.56).abs());
  Offset red(double s) => seam != null
      ? Offset(seam.dx, seam.dy - 4 * u)
      : Offset(first.x + first.w - s * 0.2 * u, first.y + s * 0.2 * u);
  put(red, fits(132, red), const Color(0xFFE2261F), 1);

  final last = prints.reduce(
    (p, c) =>
        c.right > p.right + 1 || (c.right > p.right - 1 && c.y > p.y) ? c : p,
  );
  final side = minBy(sides, (p) => (p.dy - all.top - all.height * 0.52).abs());
  Offset pink(double s) => side != null
      ? Offset(side.dx - 8 * u, side.dy - 6 * u)
      : Offset(last.x + last.w - s * 0.19 * u, last.y + last.h - s * 0.5 * u);

  final low = prints.reduce(
    (p, c) => c.x < p.x - 1 || (c.x < p.x + 1 && c.y > p.y) ? c : p,
  );
  final lean = 0.2 + 0.357 * _within(math.min(low.w, low.h) / (440 * u), 0, 1);
  Offset cream(double s) => Offset(
    low.x + s * lean * u,
    math.min(low.y + low.h - s * 0.19 * u, bottom - s * 0.5 * u),
  );
  final pair = math.min(fits(115, pink), fits(115, cream));
  put(pink, pair, const Color(0xFFF27F8F), 3);
  put(cream, pair, const Color(0xFFFFF4E2), 4);
  return magnets;
}

List<_Box> _grain(int count, double width, double height) {
  final u = width / 100;
  final gap = u * 1.3;
  final top = height * 0.1;
  final end = height * 0.9;
  final barsHeight = u * 5.2 * 3 + gap * 2;
  final columns = height / width <= 1.5 && count > 6 ? 3 : 2;

  final List<int> counts;
  if (columns == 2) {
    counts = [(count / 2).ceil(), count ~/ 2];
  } else {
    final a = ((count - 2) / 3).ceil() + (count % 3 == 0 ? 1 : 0);
    final b = ((count - 1) / 3).ceil();
    counts = [a, b, count - a - b];
  }
  final widths = columns == 2 ? [u * 41, u * 41] : [u * 27, u * 26, u * 27];
  final total = widths.sum + gap * (columns - 1);

  final boxes = <_Box>[];
  var x = (width - total) / 2;
  for (var column = 0; column < columns; column++) {
    final isFirst = column == 0;
    final isLast = column == columns - 1;
    final from = isFirst ? top + u * 5 : top;
    final to = isLast
        ? end - barsHeight - gap - u * 4
        : isFirst
        ? end
        : end - u * 3;
    final n = counts[column];
    final parts = [
      for (var i = 0; i < n; i++)
        (isFirst ? const [1.08, 0.94, 1.0] : const [0.92, 1.05, 0.95])[i % 3],
    ];
    final sum = parts.sum;
    final free = to - from - gap * (n - 1);
    var y = from;
    for (var i = 0; i < n; i++) {
      final cut = columns == 3 && column == 1
          ? 1.0
          : isFirst
          ? const [1.0, 0.87, 0.95, 0.85, 1.0][i % 5]
          : const [0.76, 1.0, 0.86, 0.95][i % 4];
      final w = widths[column] * cut;
      final h = free * parts[i] / sum;
      boxes.add(_Box(isFirst ? x + widths[column] - w : x, y, w, h));
      y += h + gap;
    }
    if (isLast) {
      boxes.add(
        _Box(x, to + gap, widths[column] * 0.86, barsHeight, kind: _Kind.bars),
      );
    }
    x += widths[column] + gap;
  }
  return boxes;
}
