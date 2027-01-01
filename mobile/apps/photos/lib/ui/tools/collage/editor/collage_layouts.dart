import "dart:math" as math;
import "dart:ui";

import "package:flutter/foundation.dart" show listEquals;
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";

const int collageMinPhotos = 2;
const int collageMaxPhotos = 9;

const double collageMaxCellStretch = 3;

const double collageMinCellSide = 60 / 358;

const double _slack = 1e-9;

CollageLayout _rows(String id, List<int> c) => CollageLayout.rows(id, c);
CollageLayout _cols(String id, List<int> c) => CollageLayout.columns(id, c);
CollageLayout _grid(String id, int cols, int rows, List<List<int>> t) =>
    CollageLayout.grid(id, cols, rows, t);

Map<int, List<CollageLayout>> _locked(Map<int, List<CollageLayout>> byCount) =>
    Map.unmodifiable({
      for (final n in byCount.keys)
        n: List<CollageLayout>.unmodifiable(byCount[n]!),
    });

final Map<int, List<CollageLayout>> collageLayoutCatalogue = _locked({
  2: [
    _cols("2-side", [1, 1]),
    _rows("2-stack", [1, 1]),
    _grid("2-big-left", 3, 1, [
      [0, 0, 2, 1],
      [2, 0, 1, 1],
    ]),
    _grid("2-big-right", 3, 1, [
      [0, 0, 1, 1],
      [1, 0, 2, 1],
    ]),
    _grid("2-big-top", 1, 3, [
      [0, 0, 1, 2],
      [0, 2, 1, 1],
    ]),
    _grid("2-big-bottom", 1, 3, [
      [0, 0, 1, 1],
      [0, 1, 1, 2],
    ]),
  ],
  3: [
    _rows("3-top", [1, 2]),
    _cols("3-left", [1, 2]),
    _rows("3-stack", [1, 1, 1]),
    _grid("3-big-left", 3, 2, [
      [0, 0, 2, 2],
      [2, 0, 1, 1],
      [2, 1, 1, 1],
    ]),
    _grid("3-strip", 3, 2, [
      [0, 0, 3, 1],
      [0, 1, 1, 1],
      [1, 1, 2, 1],
    ]),
    _rows("3-bottom", [2, 1]),
    _cols("3-right", [2, 1]),
    _cols("3-side", [1, 1, 1]),
  ],
  4: [
    _rows("4-grid", [2, 2]),
    _rows("4-middle", [1, 2, 1]),
    _grid("4-big", 3, 3, [
      [0, 0, 2, 2],
      [2, 0, 1, 1],
      [2, 1, 1, 1],
      [0, 2, 3, 1],
    ]),
    _rows("4-top", [1, 3]),
    _cols("4-left", [1, 3]),
    _rows("4-bottom", [3, 1]),
    _cols("4-side", [1, 1, 1, 1]),
    _rows("4-stack", [1, 1, 1, 1]),
  ],
  5: [
    _cols("5-two-three", [2, 3]),
    _rows("5-middle", [2, 1, 2]),
    _rows("5-two-over-three", [2, 3]),
    _rows("5-three-over-two", [3, 2]),
    _grid("5-big", 6, 3, [
      [0, 0, 4, 2],
      [4, 0, 2, 1],
      [4, 1, 2, 1],
      [0, 2, 3, 1],
      [3, 2, 3, 1],
    ]),
    _cols("5-three-two", [3, 2]),
    _rows("5-top", [1, 2, 2]),
  ],
  6: [
    _grid("6-big", 3, 3, [
      [0, 0, 2, 2],
      [2, 0, 1, 1],
      [2, 1, 1, 1],
      [0, 2, 1, 1],
      [1, 2, 1, 1],
      [2, 2, 1, 1],
    ]),
    _rows("6-two-wide", [2, 2, 2]),
    _rows("6-three-wide", [3, 3]),
    _rows("6-steps", [1, 2, 3]),
    _rows("6-steps-up", [3, 2, 1]),
    _cols("6-columns", [1, 2, 3]),
  ],
  7: [
    _rows("7-middle", [2, 3, 2]),
    _grid("7-big", 3, 4, [
      [0, 0, 2, 2],
      [2, 0, 1, 1],
      [2, 1, 1, 1],
      [0, 2, 1, 1],
      [1, 2, 1, 1],
      [2, 2, 1, 1],
      [0, 3, 3, 1],
    ]),
    _rows("7-one-middle", [3, 1, 3]),
    _rows("7-top", [1, 3, 3]),
    _rows("7-three-four", [3, 4]),
    _rows("7-two-two-three", [2, 2, 3]),
  ],
  8: [
    _rows("8-middle", [3, 2, 3]),
    _grid("8-big", 4, 3, [
      [0, 0, 2, 2],
      [2, 0, 2, 1],
      [2, 1, 1, 1],
      [3, 1, 1, 1],
      [0, 2, 1, 1],
      [1, 2, 1, 1],
      [2, 2, 1, 1],
      [3, 2, 1, 1],
    ]),
    _rows("8-two-wide", [2, 2, 2, 2]),
    _rows("8-four-wide", [4, 4]),
    _rows("8-two-three-three", [2, 3, 3]),
    _rows("8-three-three-two", [3, 3, 2]),
  ],
  9: [
    _rows("9-grid", [3, 3, 3]),
    _grid("9-big", 3, 4, [
      [0, 0, 2, 2],
      [2, 0, 1, 1],
      [2, 1, 1, 1],
      [0, 2, 1, 1],
      [1, 2, 1, 1],
      [2, 2, 1, 1],
      [0, 3, 1, 1],
      [1, 3, 1, 1],
      [2, 3, 1, 1],
    ]),
    _rows("9-steps", [2, 3, 4]),
    _rows("9-one-middle", [4, 1, 4]),
    _rows("9-two-three-two-two", [2, 3, 2, 2]),
    _rows("9-three-two-four", [3, 2, 4]),
  ],
});

List<CollageLayout> collageLayoutsFor(int count, CollageShape shape) =>
    collageBalancedFirst(
      collageLayoutsThatFit(
        collageLayoutCatalogue[count] ?? const <CollageLayout>[],
        shape.ratio,
      ),
      shape.ratio,
    );

double _pastLimits(CollageLayout layout, double ratio) {
  final side = collageSmallestCellSide(layout, ratio);
  return math.max(
    collageWorstCellStretch(layout, ratio) / collageMaxCellStretch,
    side > 0 ? collageMinCellSide / side : double.infinity,
  );
}

List<CollageLayout> collageLayoutsThatFit(
  List<CollageLayout> all,
  double ratio,
) {
  final past = [for (final l in all) _pastLimits(l, ratio)];
  final byFit = [for (var i = 0; i < all.length; i++) i]
    ..sort((a, b) {
      final fit = past[a].compareTo(past[b]);
      return fit != 0 ? fit : a.compareTo(b);
    });
  final nearest = byFit.take(2).toSet();
  return [
    for (var i = 0; i < all.length; i++)
      if (past[i] <= 1 + _slack || nearest.contains(i)) all[i],
  ];
}

List<CollageLayout> collageBalancedFirst(
  List<CollageLayout> layouts,
  double ratio,
) {
  if (layouts.length < 2) return [...layouts];
  var best = 0;
  var least = collageLayoutUnevenness(layouts[0], ratio);
  for (var i = 1; i < layouts.length; i++) {
    final unevenness = collageLayoutUnevenness(layouts[i], ratio);
    if (unevenness < least - _slack) {
      best = i;
      least = unevenness;
    }
  }
  return [
    layouts[best],
    for (var i = 0; i < layouts.length; i++)
      if (i != best) layouts[i],
  ];
}

enum CollageSmartKind {
  columns("cols"),

  rows("rows");

  const CollageSmartKind(this.prefix);

  final String prefix;

  String idOf(List<int> counts) => "$prefix:${counts.join(",")}";
}

const double _near = 0.05;

const double _maxUneven = 6;

const int _maxColumns = 4;

const double _minSeen = 0.5;

typedef _Cut = ({int run, int place, double at});

List<Rect>? collageSmartCells(
  CollageSmartKind kind,
  List<int> counts,
  List<double> shapes,
) {
  if (counts.isEmpty || counts.any((c) => c < 1 || c > shapes.length)) {
    return null;
  }
  if (counts.fold(0, (sum, c) => sum + c) != shapes.length) return null;
  final isColumns = kind == CollageSmartKind.columns;

  final want = [for (final s in shapes) isColumns ? 1 / s : s];
  if ([...shapes, ...want].any((v) => !(v > 0) || !v.isFinite)) return null;

  final lines = <List<double>>[];
  final thick = <double>[];
  var at = 0;
  for (final c in counts) {
    final run = want.sublist(at, at + c);
    lines.add(_cutsOf(run));
    thick.add(isColumns ? 1 : 1 / _sum(run));
    at += c;
  }
  final edge = _cutsOf(thick);

  _lineUp(lines);

  final cells = <Rect>[
    for (var r = 0; r < lines.length; r++)
      for (var j = 0; j < lines[r].length - 1; j++)
        isColumns
            ? Rect.fromLTRB(edge[r], lines[r][j], edge[r + 1], lines[r][j + 1])
            : Rect.fromLTRB(lines[r][j], edge[r], lines[r][j + 1], edge[r + 1]),
  ];
  return cells.every((c) => c.isFinite) ? List.unmodifiable(cells) : null;
}

double _sum(List<double> parts) => parts.fold(0, (sum, v) => sum + v);

List<double> _cutsOf(List<double> parts) {
  final all = _sum(parts);
  final cuts = <double>[0];
  var sum = 0.0;
  for (final part in parts.take(parts.length - 1)) {
    sum += part;
    cuts.add(sum / all);
  }
  return cuts..add(1);
}

void _lineUp(List<List<double>> lines) {
  final cuts = <_Cut>[
    for (var r = 0; r < lines.length; r++)
      for (var j = 1; j < lines[r].length - 1; j++)
        (run: r, place: j, at: lines[r][j]),
  ];
  cuts.sort((a, b) {
    final byPlace = a.at.compareTo(b.at);
    if (byPlace != 0) return byPlace;
    return a.run != b.run ? a.run - b.run : a.place - b.place;
  });
  var group = <_Cut>[];
  void settle() {
    if (group.length > 1) {
      final base = group.first.at;
      final over = group.fold(0.0, (sum, c) => sum + (c.at - base));
      final mean = base + over / group.length;
      for (final c in group) {
        lines[c.run][c.place] = mean;
      }
    }
    group = [];
  }

  for (final cut in cuts) {
    if (group.isNotEmpty &&
        (cut.at - group.last.at >= _near ||
            group.any((c) => c.run == cut.run))) {
      settle();
    }
    group.add(cut);
  }
  settle();
}

bool collageSmartFits(List<Rect> cells, double ratio) => cells.every((c) {
  final shape = c.width / c.height * ratio;
  final stretch = math.max(shape, 1 / shape);
  final side = math.min(c.width, c.height / ratio);
  return stretch <= collageMaxCellStretch + _slack &&
      side >= collageMinCellSide - _slack;
});

List<double> collageSmartSeen(
  List<Rect> cells,
  List<double> shapes,
  double ratio,
) => [
  for (var i = 0; i < cells.length; i++)
    _seen(cells[i].width / cells[i].height * ratio, shapes[i]),
];

double _seen(double cell, double photo) => math.min(cell / photo, photo / cell);

CollageLayout? collageSmartBest(
  CollageSmartKind kind,
  List<double> shapes,
  double ratio,
) {
  final n = shapes.length;
  if (n < 2 || n > collageMaxPhotos) return null;
  final most = kind == CollageSmartKind.columns ? math.min(n, _maxColumns) : n;
  final passed = <({List<int> counts, List<Rect> cells, double mean})>[];

  void judge(List<int> counts) {
    final cells = collageSmartCells(kind, counts, shapes);
    if (cells == null || !collageSmartFits(cells, ratio)) return;
    final seen = collageSmartSeen(cells, shapes, ratio);
    if (!(seen.reduce(math.min) >= _minSeen)) return;
    final areas = [for (final c in cells) c.width * c.height];
    if (areas.reduce(math.max) > _maxUneven * areas.reduce(math.min) + _slack) {
      return;
    }
    final mean = seen.fold(0.0, (sum, s) => sum + s) / n;
    passed.add((counts: counts, cells: cells, mean: mean));
  }

  void cut(List<int> counts, int left, int runs) {
    if (runs == 1) return judge([...counts, left]);
    for (var c = 1; c <= left - (runs - 1); c++) {
      cut([...counts, c], left - c, runs - 1);
    }
  }

  for (var runs = 1; runs <= most; runs++) {
    cut(const [], n, runs);
  }
  if (passed.isEmpty) return null;
  final top = passed.map((p) => p.mean).reduce(math.max);
  final best = passed.firstWhere((p) => p.mean >= top - _slack);
  return CollageLayout(kind.idOf(best.counts), best.cells);
}

typedef CollageMade = ({CollageSmartKind kind, List<int> counts});

const int _maxOffered = 8;

const int _maxInStrip = 6;

const double _alike = 0.14;

final RegExp _madeId = RegExp(r"^(cols|rows):([1-9]\d*(?:,[1-9]\d*)*)$");

CollageMade? collageMadeOf(String id) {
  final match = _madeId.firstMatch(id);
  if (match == null) return null;
  final counts = [
    for (final c in match.group(2)!.split(",")) int.tryParse(c) ?? 0,
  ];
  if (counts.contains(0)) return null;
  final kind = CollageSmartKind.values.firstWhere(
    (k) => k.prefix == match.group(1),
  );
  return (kind: kind, counts: counts);
}

List<double> _shapesOf(CollageState state) => [
  for (final p in state.photos) p.shape,
];

bool _stripFits(int count) => count >= collageMinPhotos && count <= _maxInStrip;

CollageLayout _strip(String id, int count) => id == CollageLayout.stripAcross
    ? CollageLayout.rows(id, [count])
    : CollageLayout.columns(id, [count]);

List<CollageLayout> collageArrangements(CollageState state) {
  final count = state.photos.length;
  final fixed = collageLayoutsFor(count, state.shape);
  if (fixed.isEmpty) return [state.layout];

  final shapes = _shapesOf(state);
  bool isNew(CollageLayout layout, List<CollageLayout> among) =>
      !among.any((o) => o.id == layout.id || _lookAlike(layout, o));

  final head = [fixed.first];
  final inUse = collageMadeOf(state.layout.id)?.kind;
  for (final kind in CollageSmartKind.values) {
    if (kind == inUse && state.layout.count == count) {
      head.add(state.layout);
      continue;
    }
    final made = collageSmartBest(kind, shapes, state.shape.ratio);
    if (made != null && isNew(made, head)) head.add(made);
  }
  final strips = [
    if (_stripFits(count))
      for (final id in const [
        CollageLayout.stripAcross,
        CollageLayout.stripDown,
      ])
        _strip(id, count),
  ];
  for (final layout in fixed.skip(1)) {
    if (head.length + strips.length < _maxOffered && isNew(layout, head)) {
      head.add(layout);
    }
  }
  final all = [...head, ...strips];
  if (!all.any((l) => l.id == state.layout.id)) {
    final inUse = _withId(fixed, state.layout.id);
    if (inUse != null) all.insert(head.length, inUse);
  }
  return all;
}

CollageLayout? _withId(List<CollageLayout> layouts, String id) =>
    layouts.where((l) => l.id == id).firstOrNull;

double _apart(Rect a, Rect b) => math.max(
  math.max((a.left - b.left).abs(), (a.top - b.top).abs()),
  math.max((a.right - b.right).abs(), (a.bottom - b.bottom).abs()),
);

bool _lookAlike(CollageLayout a, CollageLayout b) {
  if (a.count != b.count) return false;
  final left = [...b.cells];
  for (final cell in a.cells) {
    var best = 0;
    for (var i = 1; i < left.length; i++) {
      if (_apart(cell, left[i]) < _apart(cell, left[best])) best = i;
    }
    if (!(_apart(cell, left[best]) <= _alike)) return false;
    left.removeAt(best);
  }
  return true;
}

int collageArrangementIndex(
  List<CollageLayout> arrangements,
  CollageLayout inUse,
) {
  final made = collageMadeOf(inUse.id);
  final at = arrangements.indexWhere(
    made == null
        ? (l) => l.id == inUse.id
        : (l) => l.id.startsWith("${made.kind.prefix}:"),
  );
  return math.max(0, at);
}

CollageState collageTidy(CollageState state) {
  final inUse = state.layout;
  final layout = _suited(state);
  return layout == null ||
          (layout.id == inUse.id && listEquals(layout.cells, inUse.cells))
      ? state
      : state.copyWith(layout: layout);
}

CollageLayout? _suited(CollageState state) {
  final count = state.photos.length;
  final fixed = collageLayoutsFor(count, state.shape);
  if (fixed.isEmpty) return null;

  final id = state.layout.id;
  if (state.layout.isStrip) {
    return _stripFits(count) ? _strip(id, count) : fixed.first;
  }
  final made = collageMadeOf(id);
  if (made == null) return _withId(fixed, id) ?? fixed.first;

  final shapes = _shapesOf(state);
  final ratio = state.shape.ratio;
  final cells = collageSmartCells(made.kind, made.counts, shapes);
  if (cells != null && collageSmartFits(cells, ratio)) {
    return CollageLayout(id, cells);
  }
  return collageSmartBest(made.kind, shapes, ratio) ?? fixed.first;
}
