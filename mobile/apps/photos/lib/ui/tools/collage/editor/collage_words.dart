import "dart:math" as math;

import "package:ente_components/ente_components.dart";
import "package:flutter/foundation.dart" show listEquals;
import "package:flutter/painting.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";

CollageState collageRewriteWord(CollageState state, CollageWord written) {
  final page = Size(state.ratio, 1);
  final after = collageWordRect(collageFittedWord(written, page), page);
  CollageWord kept(CollageWord old) {
    final before = collageWordRect(collageFittedWord(old, page), page);
    return written.copyWith(
      isFreeAcross:
          written.isFreeAcross &&
          after.left >= math.min(0, before.left) - _speck &&
          after.right <= math.max(page.width, before.right) + _speck,
      isFreeDown:
          written.isFreeDown &&
          after.top >= math.min(0, before.top) - _speck &&
          after.bottom <= math.max(page.height, before.bottom) + _speck,
    );
  }

  return state.copyWith(
    words: [
      for (final word in state.words)
        if (word.id == written.id) kept(word) else word,
    ],
  );
}

CollageState collageApart(CollageState next, CollageState before) {
  final old = {for (final word in before.words) word.id: word};
  bool isAsBefore(CollageWord word) => identical(old[word.id]?.home, word.home);
  final isUntouched =
      next.words.length == before.words.length && next.words.every(isAsBefore);

  final page = collagePageOf(next);
  var from = collagePageOf(before);
  var words = next.words;
  if (isUntouched && from == page) {
    words = [for (final word in words) old[word.id]!];
    from = before.wordsPage ?? from;
    return next.copyWith(
      words: listEquals(words, next.words) ? null : words,
      wordsPage: from,
    );
  }
  if (isUntouched) {
    from = before.wordsPage ?? from;
    words = [for (final word in words) word.home];
  } else {
    words = [
      for (final word in words)
        if (old[word.id] case final seen? when isAsBefore(word))
          seen.movedFrom == null ? seen : seen.copyWith()
        else
          word,
    ];
  }
  if (from != page) words = _movedApart(words, from, next);
  bool isSeenTheSame(CollageWord a, CollageWord b) =>
      identical(a.home, b.home) &&
      a.center == b.center &&
      a.isFreeAcross == b.isFreeAcross &&
      a.isFreeDown == b.isFreeDown;
  final isSame = words.indexed.every(
    (at) => isSeenTheSame(at.$2, next.words[at.$1]),
  );
  return next.copyWith(words: isSame ? null : words, wordsPage: from);
}

List<CollageWord> _movedApart(
  List<CollageWord> words,
  CollagePage from,
  CollageState state,
) {
  final page = collagePageOf(state);
  final size = Size(page.ratio, 1);
  final drawn = Map<CollageWord, CollageWord>.identity();
  final ends = Map<CollageWord, List<Offset>>.identity();
  final first = Map<CollageWord, List<Offset>>.identity();
  CollageWord fitted(CollageWord word) =>
      drawn[word] ??= collageFittedWord(word, size, corner: page.corner);
  double wasOnTop(CollageWord a, CollageWord b) => _onTop(
    first[a.home] ??= _endsOn(from, a.home),
    first[b.home] ??= _endsOn(from, b.home),
  );
  bool isInTheWay(CollageWord a, CollageWord b) {
    final now = _onTop(
      ends[a] ??= collageWordEnds(fitted(a), size),
      ends[b] ??= collageWordEnds(fitted(b), size),
    );
    if (now == 0) return false;
    final was = wasOnTop(a, b);
    return was == 0 || was < _pile && now > was + 0.1;
  }

  final piles = <List<CollageWord>>[];
  for (final word in words) {
    final under = [
      for (final pile in piles)
        if (pile.any((other) => wasOnTop(other, word) >= _pile)) pile,
    ];
    piles
      ..removeWhere(under.contains)
      ..add([for (final pile in under) ...pile, word]);
  }
  piles.sort((a, b) => words.indexOf(a.first) - words.indexOf(b.first));

  CollageWord movedTo(CollageWord word, Offset center) {
    final moved = word.copyWith(center: center, movedFrom: word);
    if (!word.isFreeAcross && !word.isFreeDown) return moved;
    final whole = moved.copyWith(
      isFreeAcross: false,
      isFreeDown: false,
      movedFrom: word,
    );
    final (a, b) = (fitted(moved), fitted(whole));
    return a.size == b.size && a.center == b.center ? moved : whole;
  }

  double widthOf(List<CollageWord> pile) => pile
      .map((word) => collageWordRect(fitted(word), size).width)
      .reduce(math.max);

  List<CollageWord> arranged(
    Set<String> loose, {
    Offset Function(Offset)? wish,
    bool isWidestFirst = false,
  }) {
    final placed = <String, CollageWord>{};
    bool isClear(List<CollageWord> pile) => pile.indexed.every(
      (at) => !placed.values
          .followedBy(pile.take(at.$1))
          .any((other) => isInTheWay(other, at.$2)),
    );
    void place(List<CollageWord> pile) =>
        placed.addAll({for (final word in pile) word.id: word});
    final free = <(String, int), Offset>{};
    Offset freeSpot(CollageWord word) =>
        free[(word.id, placed.length)] ??= _freeSpot(
          state.copyWith(words: [for (final word in words) ?placed[word.id]]),
          word.copyWith(isFreeAcross: false, isFreeDown: false),
          under: words
              .skip(words.indexOf(word) + 1)
              .where((word) => placed.containsKey(word.id))
              .length,
        );

    List<CollageWord>? clearSpot(List<CollageWord> pile) {
      List<CollageWord>? at(CollageWord word, Offset center) {
        final off = center - fitted(word).center;
        final moved = [
          for (final one in pile) movedTo(one, fitted(one).center + off),
        ];
        return isClear(moved) ? moved : null;
      }

      if (wish == null) {
        for (final word in pile) {
          final spot = freeSpot(word);
          if (at(word, spot) case final moved?) return moved;
        }
      }
      final home = fitted(pile.first).center;
      final asked = wish?.call(home) ?? home;
      double far(Offset spot) => Offset(
        (spot.dx - asked.dx) * size.width,
        spot.dy - asked.dy,
      ).distanceSquared;
      const across = 32;
      const down = 12;
      final own = collageWordRect(fitted(pile.first), size);
      final taken = [
        for (final word in placed.values) collageWordRect(fitted(word), size),
      ];
      final columns = [
        asked.dx,
        for (final Rect(:left, :right) in taken) ...[
          (left - own.width / 2) / size.width,
          (right + own.width / 2) / size.width,
        ],
      ];
      final rows = [
        asked.dy,
        for (final Rect(:top, :bottom) in taken) ...[
          top - own.height / 2,
          bottom + own.height / 2,
        ],
      ];
      final spots = [
        for (final y in rows)
          for (final x in columns)
            if (x >= 0 && x <= 1 && y >= 0 && y <= 1) Offset(x, y),
        for (var y = 0; y <= down; y++)
          for (var x = 0; x <= across; x++) Offset(x / across, y / down),
      ]..sort((a, b) => far(a).compareTo(far(b)));
      final word = pile.first;
      final inWay = [
        if (pile.length == 1 && word.angle == 0)
          for (final other in placed.values)
            if (other.angle == 0 && wasOnTop(other, word) == 0)
              collageWordRect(fitted(other), size).deflate(_speck),
      ];
      final radius = page.corner * size.shortestSide;
      final (halfX, halfY) = (own.width / 2, own.height / 2);
      bool isHopeless(Offset spot) {
        final x = (spot.dx * size.width).clamp(halfX, size.width - halfX);
        final y = spot.dy.clamp(halfY, size.height - halfY);
        final box = Rect.fromCenter(
          center: Offset(x, y),
          width: own.width,
          height: own.height,
        );
        final isClearOfCorners =
            box.left >= radius && box.right <= size.width - radius ||
            box.top >= radius && box.bottom <= size.height - radius;
        return isClearOfCorners && inWay.any(box.overlaps);
      }

      for (final spot in spots) {
        if (inWay.isNotEmpty && isHopeless(spot)) continue;
        if (at(word, spot) case final moved?) return moved;
      }
      return null;
    }

    final others = <List<CollageWord>>[];
    for (final pile in piles) {
      if (!pile.any((word) => loose.contains(word.id)) && isClear(pile)) {
        place(pile);
      } else {
        others.add(pile);
      }
    }
    if (isWidestFirst) {
      others.sort((a, b) => widthOf(b).compareTo(widthOf(a)));
    }
    for (final pile in others) {
      if (clearSpot(pile) case final moved?) {
        place(moved);
        continue;
      }
      for (final word in pile) {
        if (!loose.contains(word.id) && isClear([word])) {
          place([word]);
        } else if (clearSpot([word]) case final moved?) {
          place(moved);
        } else {
          final spot = freeSpot(word);
          place([movedTo(word, spot)]);
        }
      }
    }
    return [for (final word in words) placed[word.id]!];
  }

  Set<String> crowded(List<CollageWord> words) => {
    for (final (i, word) in words.indexed)
      for (final other in words.take(i))
        if (isInTheWay(other, word)) ...[word.id, other.id],
  };

  final close = arranged(const {});
  final loose = crowded(close);
  if (loose.isEmpty) return close;
  if (piles.length == words.length &&
      words.every((word) => !word.isFreeAcross && !word.isFreeDown)) {
    final boxes = [
      for (final word in words)
        if (word.angle == 0) collageWordRect(fitted(word), size),
    ];
    if (boxes.isNotEmpty) {
      final rows = (1.1 / boxes.map((box) => box.height).reduce(math.min))
          .floor();
      final across = boxes.fold(0.0, (sum, box) => sum + box.width);
      if (across > rows * size.width * 1.1) return close;
    }
  }
  double side(double part) => part <= 0.5 ? 0 : 1;
  for (final ids in [
    loose,
    {for (final word in words) word.id},
  ]) {
    for (final wish in [
      (Offset at) => Offset(at.dx, side(at.dy)),
      (Offset at) => Offset(side(at.dx), at.dy),
      (Offset at) => Offset(side(at.dx), side(at.dy)),
    ]) {
      for (final isWidestFirst in [false, true]) {
        final next = arranged(ids, wish: wish, isWidestFirst: isWidestFirst);
        if (crowded(next).isEmpty) return next;
      }
    }
  }
  return close;
}

const double _pile = 0.5;

List<Offset> _endsOn(CollagePage page, CollageWord word) {
  final size = Size(page.ratio, 1);
  return collageWordEnds(
    collageFittedWord(word, size, corner: page.corner),
    size,
  );
}

double _onTop(List<Offset> endsOfA, List<Offset> endsOfB) {
  final sides = [
    for (final box in [endsOfA, endsOfB]) ...[box[1] - box[0], box[2] - box[0]],
  ];
  var least = double.infinity;
  for (final side in sides) {
    final along = side / side.distance;
    double far(Offset end) => end.dx * along.dx + end.dy * along.dy;
    final ofA = endsOfA.map(far);
    final ofB = endsOfB.map(far);
    final from = math.max(ofA.reduce(math.min), ofB.reduce(math.min));
    final to = math.min(ofA.reduce(math.max), ofB.reduce(math.max));
    if (to - from <= _speck) return 0;
    least = math.min(least, to - from);
  }
  return least / sides.map((side) => side.distance).reduce(math.min);
}

const double _speck = 1e-6;

CollageState collageRemoveWord(CollageState state, String id) => state.copyWith(
  words: [
    for (final word in state.words)
      if (word.id != id) word,
  ],
);

(CollageState, String) collageAddWord(CollageState state, CollageWord draft) {
  var last = 0;
  for (final word in state.words) {
    if (!word.id.startsWith(_wordId)) continue;
    last = math.max(last, int.tryParse(word.id.substring(_wordId.length)) ?? 0);
  }
  final id = "$_wordId${last + 1}";
  final word = draft.copyWith(
    id: id,
    center: _freeSpot(state, draft),
    isFreeAcross: false,
    isFreeDown: false,
  );
  return (state.copyWith(words: [...state.words, word]), id);
}

const String _wordId = "word-";

Offset _freeSpot(CollageState state, CollageWord draft, {int under = 0}) {
  final page = Size(state.ratio, 1);
  final corner = collageCornerPart(state);
  CollageWord fitted(CollageWord word) =>
      collageFittedWord(word, page, corner: corner);
  final taken = [
    for (final word in state.words) collageWordRect(fitted(word), page),
  ];
  final Size(:width, :height) = collageWordRect(fitted(draft), page).size;

  Rect at(double x, double y) {
    final asked = draft.copyWith(center: Offset(x / page.width, y));
    final Offset(:dx, :dy) = fitted(asked).center;
    return Rect.fromCenter(
      center: Offset(dx * page.width, dy),
      width: width,
      height: height,
    );
  }

  bool isFree(Rect spot) => !taken.any(spot.overlaps);
  Offset part(Rect spot) => Offset(spot.center.dx / page.width, spot.center.dy);

  final asked = Offset(draft.center.dx * page.width, draft.center.dy);
  final line = math.max(0.08, 0.12 * state.ratio);
  final column = [
    for (var y = asked.dy; y < 0.91; y += line) y,
    for (var y = asked.dy - line; y > 0.09; y -= line) y,
  ];
  for (final y in column) {
    final spot = at(asked.dx, (y * 100).roundToDouble() / 100);
    if (isFree(spot)) return part(spot);
  }

  for (final gap in [0.015 * page.width, _speck]) {
    final spots = [
      for (final x in [
        asked.dx,
        0.0,
        page.width,
        for (final word in taken) ...[
          word.left - gap - width / 2,
          word.right + gap + width / 2,
        ],
      ])
        for (final y in [
          asked.dy,
          0.0,
          page.height,
          for (final word in taken) ...[
            word.top - gap - height / 2,
            word.bottom + gap + height / 2,
          ],
        ])
          at(x, y),
    ]..sort((a, b) => _apart(a, asked).compareTo(_apart(b, asked)));
    for (final spot in spots) {
      if (isFree(spot)) return part(spot);
    }
  }

  const parts = 12;
  final below = taken.length - under;
  List<Offset> openOf(Rect word, int newer) => [
    for (var n = 0; n < parts * parts; n++)
      Offset(
        word.left + word.width * (n % parts + 0.5) / parts,
        word.top + word.height * (n ~/ parts + 0.5) / parts,
      ),
  ]..removeWhere((at) => taken.skip(newer).any((word) => word.contains(at)));
  final open = [for (var i = 0; i < below; i++) openOf(taken[i], i + 1)]
    ..removeWhere((points) => points.isEmpty);

  int showing(Rect spot, int most) {
    var least = openOf(spot, below).length;
    for (final points in open) {
      if (least <= most) break;
      var shown = 0;
      for (final at in points) {
        if (!spot.contains(at)) shown++;
      }
      least = math.min(least, shown);
    }
    return least;
  }

  var best = at(asked.dx, asked.dy);
  var most = showing(best, -1);
  for (var n = 0; n < 41 * 13; n++) {
    final spot = at(
      width / 2 + (page.width - width) * (n % 41) / 40,
      height / 2 + (page.height - height) * (n ~/ 41) / 12,
    );
    final shows = showing(spot, most);
    if (shows > most) (best, most) = (spot, shows);
  }
  return part(best);
}

double _apart(Rect spot, Offset from) => (spot.center - from).distanceSquared;

const double _fillCorner = 0.42;

String _family(CollageFont font) => switch (font) {
  CollageFont.inter => TextStyles.fontFamily,
  CollageFont.outfit => TextStyles.outfitFontFamily,
  CollageFont.gochiHand => "Gochi Hand",
};

FontWeight _weight(CollageWord word) =>
    word.font == CollageFont.gochiHand ? FontWeight.w400 : FontWeight.w500;

double _lineHeight(CollageWord word) => switch (word.font) {
  CollageFont.inter => 1.25,
  CollageFont.outfit => 1.2,
  CollageFont.gochiHand => 1.12,
};

EdgeInsets _padding(CollageWord word) => word.isFilled
    ? const EdgeInsets.symmetric(vertical: 0.22, horizontal: 0.55)
    : const EdgeInsets.symmetric(vertical: 0.12, horizontal: 0.3);

TextStyle collageWordStyle(CollageWord word, double px) => TextStyle(
  fontFamily: "packages/${TextStyles.fontPackage}/${_family(word.font)}",
  fontSize: px,
  fontWeight: _weight(word),
  height: _lineHeight(word),
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: 0,
  color: word.isFilled ? collageInkOn(word.color) : word.color,
  decoration: TextDecoration.none,
);

Color collageInkOn(Color color) {
  final light = color.r * 0.299 + color.g * 0.587 + color.b * 0.114;
  return light * 255 > 150 ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
}

final RegExp _letter = RegExp(r"\p{L}", unicode: true);

TextDirection collageReadingDirection(String text) {
  final first = _letter.firstMatch(text)?[0]?.runes.first ?? 0;
  final isRightToLeft =
      (first >= 0x0590 && first <= 0x08FF) ||
      (first >= 0xFB1D && first <= 0xFDFF) ||
      (first >= 0xFE70 && first <= 0xFEFF) ||
      (first >= 0x10800 && first <= 0x10FFF) ||
      (first >= 0x1E800 && first <= 0x1EFFF);
  return isRightToLeft ? TextDirection.rtl : TextDirection.ltr;
}

TextPainter _painter(CollageWord word, String text, double px) => TextPainter(
  text: TextSpan(text: text, style: collageWordStyle(word, px)),
  textDirection: collageReadingDirection(word.text),
);

const double collageMostEms = 291 / 34;

final Map<(CollageFont, String), List<String>> _rows = {};

List<String> collageWordRows(CollageWord word) {
  final key = (word.font, word.text);
  final known = _rows[key];
  if (known != null) return known;
  const px = 100.0;
  final rows = <String>[];
  for (final line in word.text.split("\n")) {
    if (collageEmWidth(line, word) <= collageMostEms) {
      rows.add(line);
      continue;
    }
    final painter = _painter(word, line, px)
      ..layout(maxWidth: collageMostEms * px);
    for (var at = 0; at < line.length;) {
      final end = painter.getLineBoundary(TextPosition(offset: at)).end;
      if (end <= at) {
        rows.add(line.substring(at));
        break;
      }
      rows.add(line.substring(at, end).trimRight());
      at = end;
    }
    painter.dispose();
  }
  if (_rows.length >= _mostWidths) _rows.clear();
  return _rows[key] = rows;
}

final Map<(CollageFont, String), double> _widths = {};
const int _mostWidths = 500;

double collageEmWidth(String row, CollageWord word) {
  final key = (word.font, row);
  final known = _widths[key];
  if (known != null) return known;
  const px = 100.0;
  final painter = _painter(word, row, px)..layout();
  final width = painter.width / px;
  painter.dispose();
  if (_widths.length >= _mostWidths) _widths.clear();
  return _widths[key] = width;
}

Size collageWordBox(CollageWord word, double canvasWidth) {
  final rows = collageWordRows(word);
  final widest = rows.map((row) => collageEmWidth(row, word)).reduce(math.max);
  final padding = _padding(word);
  return Size(
        widest + padding.horizontal,
        rows.length * _lineHeight(word) + padding.vertical,
      ) *
      (word.size * canvasWidth);
}

Rect collageWordRect(CollageWord word, Size size) {
  final box = collageWordBox(word, size.width);
  return collageLeaning(
    Rect.fromCenter(
      center: Offset(word.center.dx * size.width, word.center.dy * size.height),
      width: box.width,
      height: box.height,
    ),
    word.angle,
  );
}

List<Offset> collageWordEnds(CollageWord word, Size size) {
  final center = Offset(
    word.center.dx * size.width,
    word.center.dy * size.height,
  );
  return [
    for (final end in _endsOf(collageWordBox(word, size.width), word.angle))
      center + end,
  ];
}

const double _most = 0.92;

CollageWord collageFittedWord(
  CollageWord word,
  Size size, {
  double corner = 0,
  double pull = 1,
}) {
  if (size.isEmpty) return word;
  final isWholeAcross = !word.isFreeAcross;
  final isWholeDown = !word.isFreeDown || size.width >= 1.5 * size.height;
  final box = collageWordBox(word, size.width);
  final turned = collageLeaning(Offset.zero & box, word.angle);
  final tall = isWholeDown
      ? turned.height
      : math.min(box.height, turned.height);
  var less = math.min(1.0, _most * size.height / tall);
  if (isWholeAcross) less = math.min(less, _most * size.width / turned.width);
  var Offset(dx: x, dy: y) = word.center;
  final across = turned.width * less / size.width / 2;
  final down = turned.height * less / size.height / 2;
  if (isWholeAcross) x = x.clamp(across, 1 - across);
  if (isWholeDown) y = y.clamp(down, 1 - down);
  const speck = 1e-9;
  final isOverNoSide =
      x >= across - speck &&
      x <= 1 - across + speck &&
      y >= down - speck &&
      y <= 1 - down + speck;
  if (corner > 0 && pull > 0 && isOverNoSide) {
    final radius = corner * size.shortestSide;
    final ends = _endsOf(box, word.angle);
    final small = math.min(less, _mostInside(ends, size, radius));
    final at = Offset(x * size.width, y * size.height);
    final off =
        _inside(at, [for (final end in ends) end * small], size, radius) - at;
    x += off.dx * pull / size.width;
    y += off.dy * pull / size.height;
    less += (small - less) * pull;
  }
  final center = Offset(x, y);
  return less == 1 && center == word.center
      ? word
      : word.copyWith(size: word.size * less, center: center);
}

List<Offset> _endsOf(Size box, double angle) {
  final turn = angle * math.pi / 180;
  final across = Offset(math.cos(turn), math.sin(turn)) * (box.width / 2);
  final down = Offset(-math.sin(turn), math.cos(turn)) * (box.height / 2);
  return [across + down, across - down, down - across, -across - down];
}

double _mostInside(List<Offset> ends, Size size, double radius) {
  final heart = Offset(size.width / 2 - radius, size.height / 2 - radius);
  var most = double.infinity;
  for (final Offset(:dx, :dy) in ends) {
    final end = Offset(dx.abs(), dy.abs());
    final along = end.dx * heart.dx + end.dy * heart.dy;
    final under =
        along * along -
        end.distanceSquared * (heart.distanceSquared - radius * radius);
    if (under < 0) continue;
    final times = (along + math.sqrt(under)) / end.distanceSquared;
    if (end.dx * times > heart.dx && end.dy * times > heart.dy) {
      most = math.min(most, times);
    }
  }
  return most;
}

Offset _inside(Offset at, List<Offset> ends, Size size, double radius) {
  final hearts = (Offset.zero & size).deflate(radius);
  final speck = size.shortestSide * 1e-9;
  Offset back(Offset point) {
    final off =
        Offset(
          point.dx.clamp(hearts.left, hearts.right),
          point.dy.clamp(hearts.top, hearts.bottom),
        ) -
        point;
    final far = off.distance;
    return far <= radius + speck ? Offset.zero : off * (1 - radius / far);
  }

  bool isIn(Offset middle) =>
      ends.every((end) => back(middle + end) == Offset.zero);
  if (isIn(at)) return at;
  var now = at;
  for (var tries = 0; tries < 20; tries++) {
    for (final end in ends) {
      now += back(now + end);
    }
    if (isIn(now)) return now;
  }
  final middle = size.center(Offset.zero);
  var (out, clear) = (0.0, 1.0);
  for (var tries = 0; tries < 30; tries++) {
    final half = (out + clear) / 2;
    if (isIn(Offset.lerp(now, middle, half)!)) {
      clear = half;
    } else {
      out = half;
    }
  }
  return Offset.lerp(now, middle, clear)!;
}

void paintCollageWord(Canvas canvas, CollageWord word, double canvasWidth) {
  final px = word.size * canvasWidth;
  if (word.isFilled) {
    final box = collageWordBox(word, canvasWidth);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset(-box.width / 2, -box.height / 2) & box,
        Radius.circular(_fillCorner * px),
      ),
      Paint()..color = word.color,
    );
  }
  final painter = _painter(word, collageWordRows(word).join("\n"), px)
    ..textAlign = TextAlign.center
    ..layout();
  painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
  painter.dispose();
}
