import "dart:math" as math;

import "package:flutter/painting.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";

bool _hasSize(Size s) => s.isFinite && !s.isEmpty;

Size collageFitCanvas(Size available, double ratio) {
  final w = available.width;
  final h = available.height;
  if (!(w > 0) || !(h > 0) || !(ratio > 0) || !ratio.isFinite) {
    return Size.zero;
  }
  final byWidth = Size(w, w / ratio);
  final fitted = byWidth.height <= h ? byWidth : Size(h * ratio, h);
  return _hasSize(fitted) ? fitted : Size.zero;
}

double _upTo(double v, double most) => v.isNaN ? 0 : v.clamp(0.0, most);

typedef CollageFrameLines = ({
  double outer,
  double inner,
  double radius,
  double canvasRadius,
});

CollageFrameLines collageFrameLines(CollageState state, Size size) {
  if (!_hasSize(size)) {
    return (outer: 0, inner: 0, radius: 0, canvasRadius: 0);
  }
  final side = size.shortestSide;
  final frame = state.frame;
  final outer = side * _sliderPart(frame.outer, CollageFrame.maxOuter);
  final inner = side * _sliderPart(frame.inner, CollageFrame.maxInner);
  final radius = side * _sliderPart(frame.corners, CollageFrame.maxCorners);
  return (
    outer: outer,
    inner: inner,
    radius: radius,
    canvasRadius: radius > 0 ? radius + outer : 0,
  );
}

double collageCornerPart(CollageState state) => state.style.isLook
    ? 0
    : collageFrameLines(state, const Size(1, 1)).canvasRadius;

CollagePage collagePageOf(CollageState state) =>
    (ratio: state.ratio, corner: collageCornerPart(state));

double _sliderPart(double position, double most) =>
    most * _upTo(position, 100) / 100;

List<Rect> collageCellRects(CollageState state, Size size) {
  final cells = state.layout.cells;
  if (!_hasSize(size)) return [for (final _ in cells) Rect.zero];
  final lines = collageFrameLines(state, size);
  final canvas = Offset.zero & size;
  final half = lines.inner / 2;
  final margin = lines.outer - half;
  final area = Rect.fromLTWH(
    canvas.left + margin,
    canvas.top + margin,
    canvas.width - 2 * margin,
    canvas.height - 2 * margin,
  );
  return [
    for (final c in cells)
      _heldIn(
        canvas,
        Rect.fromLTRB(
          area.left + c.left * area.width + half,
          area.top + c.top * area.height + half,
          area.left + c.right * area.width - half,
          area.top + c.bottom * area.height - half,
        ),
      ),
  ];
}

Rect _heldIn(Rect canvas, Rect r) {
  if (!r.isFinite) return Rect.zero;
  final c = r.center;
  double x(double v) => v.clamp(canvas.left, canvas.right);
  double y(double v) => v.clamp(canvas.top, canvas.bottom);
  return Rect.fromLTRB(
    x(r.width < 0 ? c.dx : r.left),
    y(r.height < 0 ? c.dy : r.top),
    x(r.width < 0 ? c.dx : r.right),
    y(r.height < 0 ? c.dy : r.bottom),
  );
}

const double _onEdge = 0.002;

List<BorderRadius> collageCellCorners(CollageState state, Size size) {
  final lines = collageFrameLines(state, size);
  final radius = Radius.circular(lines.radius);
  if (lines.inner > 0 || lines.radius == 0) {
    return [for (final _ in state.layout.cells) BorderRadius.all(radius)];
  }
  Radius when(bool isRound) => isRound ? radius : Radius.zero;
  return [
    for (final c in state.layout.cells)
      BorderRadius.only(
        topLeft: when(c.left < _onEdge && c.top < _onEdge),
        topRight: when(c.right > 1 - _onEdge && c.top < _onEdge),
        bottomRight: when(c.right > 1 - _onEdge && c.bottom > 1 - _onEdge),
        bottomLeft: when(c.left < _onEdge && c.bottom > 1 - _onEdge),
      ),
  ];
}

double _coverScale(Size image, Size cell, double zoom) =>
    math.max(cell.width / image.width, cell.height / image.height) *
    (zoom.isNaN ? 1.0 : zoom.clamp(1.0, CollagePhoto.maxZoom));

Rect collagePhotoSourceRect({
  required Size image,
  required Size cell,
  required Offset focus,
  required double zoom,
}) {
  if (!_hasSize(image)) return Rect.zero;
  if (!_hasSize(cell)) return Offset.zero & image;
  final scale = _coverScale(image, cell, zoom);
  final w = math.min(cell.width / scale, image.width);
  final h = math.min(cell.height / scale, image.height);
  final cx = _clampCentre(focus.dx * image.width, w / 2, image.width);
  final cy = _clampCentre(focus.dy * image.height, h / 2, image.height);
  return Rect.fromLTRB(
    math.max(0, cx - w / 2),
    math.max(0, cy - h / 2),
    math.min(image.width, cx + w / 2),
    math.min(image.height, cy + h / 2),
  );
}

double _clampCentre(double v, double half, double extent) {
  if (half * 2 >= extent || v.isNaN) return extent / 2;
  return v.clamp(half, extent - half);
}

Offset _onPhoto(Offset focus) =>
    Offset(_zeroToOne(focus.dx), _zeroToOne(focus.dy));

double _zeroToOne(double v) => v.isNaN ? 0.5 : v.clamp(0.0, 1.0);

Offset collageClampFocus({
  required Size image,
  required Size cell,
  required Offset focus,
  required double zoom,
}) {
  if (!_hasSize(image) || !_hasSize(cell)) return _onPhoto(focus);
  final r = collagePhotoSourceRect(
    image: image,
    cell: cell,
    focus: focus,
    zoom: zoom,
  );
  return Offset(r.center.dx / image.width, r.center.dy / image.height);
}

Offset collagePanFocus({
  required Size image,
  required Size cell,
  required Offset focus,
  required double zoom,
  required Offset delta,
}) {
  if (!_hasSize(image) || !_hasSize(cell)) return _onPhoto(focus);
  final start = collageClampFocus(
    image: image,
    cell: cell,
    focus: focus,
    zoom: zoom,
  );
  final scale = _coverScale(image, cell, zoom);
  if (!(scale > 0) || !scale.isFinite) return start;
  final dx = delta.dx.isNaN ? 0.0 : delta.dx;
  final dy = delta.dy.isNaN ? 0.0 : delta.dy;
  return collageClampFocus(
    image: image,
    cell: cell,
    focus: Offset(
      start.dx - dx / scale / image.width,
      start.dy - dy / scale / image.height,
    ),
    zoom: zoom,
  );
}

bool _isBox(Rect cell) => cell.isFinite && cell.width > 0 && cell.height > 0;

double _stretch(Rect cell, double ratio) {
  if (!_isBox(cell) || !(ratio > 0)) return double.infinity;
  final r = cell.width * ratio / cell.height;
  if (!(r > 0) || !r.isFinite) return double.infinity;
  return r >= 1 ? r : 1 / r;
}

double collageWorstCellStretch(CollageLayout layout, double ratio) {
  var worst = 1.0;
  for (final c in layout.cells) {
    worst = math.max(worst, _stretch(c, ratio));
  }
  return worst;
}

double collageSmallestCellSide(CollageLayout layout, double ratio) {
  if (layout.cells.isEmpty || !(ratio > 0) || !ratio.isFinite) return 0;
  var smallest = double.infinity;
  for (final c in layout.cells) {
    if (!_isBox(c)) return 0;
    smallest = math.min(smallest, math.min(c.width, c.height / ratio));
  }
  return smallest;
}

double collageLayoutUnevenness(CollageLayout layout, double ratio) {
  final n = layout.cells.length;
  if (n == 0) return double.infinity;
  var total = 0.0;
  for (final c in layout.cells) {
    final share = c.width * c.height * n;
    if (!_isBox(c) || !(share > 0)) return double.infinity;
    total += _stretch(c, ratio) * (share >= 1 ? share : 1 / share);
  }
  return total / n;
}

typedef CollagePlacement = ({Offset offset, double angle, double scale});

CollagePlacement collagePlacePhoto(CollagePhoto photo, Size image, Size cell) {
  final angle = photo.turns * 90.0;
  final standing = photo.isSideways ? image.flipped : image;
  if (_hasSize(standing) && _hasSize(cell)) {
    final scale = _coverScale(standing, cell, photo.zoom);
    final shown = collagePhotoSourceRect(
      image: standing,
      cell: cell,
      focus: photo.focus,
      zoom: photo.zoom,
    );
    final offset = (standing.center(Offset.zero) - shown.center) * scale;
    if (scale > 0 && scale.isFinite && offset.isFinite) {
      return (offset: offset, angle: angle, scale: scale);
    }
  }
  return (offset: Offset.zero, angle: angle, scale: 1);
}

CollagePlacement collageTurning(
  CollagePlacement from,
  CollagePlacement to,
  CollagePhoto photo,
  Size image,
  Size cell,
  double t,
) {
  if (!(t < 1) || !_hasSize(image) || !_hasSize(cell)) return to;
  final e = math.max(0.0, t);
  final angle = from.angle + (to.angle - from.angle) * e;
  final offset = from.offset + (to.offset - from.offset) * e;
  final turn = angle * math.pi / 180;
  final cos = math.cos(turn);
  final sin = math.sin(turn);
  final needed = Size(
    cell.width * cos.abs() + cell.height * sin.abs(),
    cell.width * sin.abs() + cell.height * cos.abs(),
  );
  final scale = _coverScale(image, needed, photo.zoom);
  if (!offset.isFinite || !(scale > 0) || !scale.isFinite) return to;

  final halfWidth = image.width * scale / 2 + 0.5;
  final halfHeight = image.height * scale / 2 + 0.5;
  bool covers(double part) {
    for (final corner in [
      cell.topLeft(Offset.zero),
      cell.topRight(Offset.zero),
      cell.bottomLeft(Offset.zero),
      cell.bottomRight(Offset.zero),
    ]) {
      final p = corner - cell.center(Offset.zero) - offset * part;
      if ((p.dx * cos + p.dy * sin).abs() > halfWidth ||
          (p.dy * cos - p.dx * sin).abs() > halfHeight) {
        return false;
      }
    }
    return true;
  }

  if (covers(1)) return (offset: offset, angle: angle, scale: scale);
  var low = 0.0;
  var high = 1.0;
  for (var i = 0; i < 8; i++) {
    final middle = (low + high) / 2;
    if (covers(middle)) {
      low = middle;
    } else {
      high = middle;
    }
  }
  return (offset: offset * low, angle: angle, scale: scale);
}

const double _toolsGap = 8;

const double _toolsInset = 6;
const double _toolsPageInset = 8;

({Offset position, bool isAbove}) collageToolsSpot({
  required Rect photo,
  required Rect canvas,
  required double outer,
  required Rect room,
  required Size tools,
}) {
  final isFirst = photo.top <= outer + 0.5;
  final isLast = photo.bottom >= canvas.height - outer - 0.5;
  final height = tools.height;
  final overCollage = canvas.top - _toolsGap - height;
  final underCollage = canvas.bottom + _toolsGap;
  final overPhoto = canvas.top + photo.top - _toolsGap - height;
  final underPhoto = canvas.top + photo.bottom + _toolsGap;
  final lowest = room.bottom - height;
  final double y;
  var isAbove = true;
  if (isFirst && overCollage >= room.top) {
    y = overCollage;
  } else if (isLast && underCollage <= lowest) {
    y = underCollage;
    isAbove = false;
  } else if (!isFirst && overPhoto >= room.top) {
    y = overPhoto;
  } else if (!isLast && underPhoto <= lowest) {
    y = underPhoto;
    isAbove = false;
  } else {
    y = _between(underPhoto - 2 * _toolsGap - height, room.top, lowest);
  }

  final width = tools.width;
  final middle = canvas.left + photo.center.dx - width / 2;
  final (left, right) = canvas.width >= width + 2 * _toolsInset
      ? (canvas.left + _toolsInset, canvas.right - _toolsInset)
      : (room.left + _toolsPageInset, room.right - _toolsPageInset);
  final x = _between(middle, left, right - width);
  return (
    position: Offset(x.isFinite ? x : 0, y.isFinite ? y : 0),
    isAbove: isAbove,
  );
}

double _between(double v, double low, double high) =>
    math.min(math.max(v, low), high);

Offset collageInBox(Offset point, Rect rect, double degrees) {
  final turn = -degrees * math.pi / 180;
  final cos = math.cos(turn);
  final sin = math.sin(turn);
  final away = point - rect.center;
  return Offset(
    away.dx * cos - away.dy * sin + rect.width / 2,
    away.dx * sin + away.dy * cos + rect.height / 2,
  );
}

Rect collageLeaning(Rect rect, double degrees) {
  if (!rect.isFinite) return Rect.zero;
  if (!degrees.isFinite || degrees == 0) return rect;
  final turn = degrees * math.pi / 180;
  final cos = math.cos(turn).abs();
  final sin = math.sin(turn).abs();
  return Rect.fromCenter(
    center: rect.center,
    width: rect.width * cos + rect.height * sin,
    height: rect.width * sin + rect.height * cos,
  );
}
