import "dart:math" as math;
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter/foundation.dart" show visibleForTesting;
import "package:flutter/painting.dart";
import "package:flutter_image_compress/flutter_image_compress.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/tools/collage/editor/collage_rive.dart";
import "package:photos/ui/tools/collage/editor/collage_scene.dart";
import "package:photos/ui/tools/collage/editor/collage_words.dart";

const int collageMaxOriginalSide = 4096;

const Size _firstAskShape = Size(16, 9);

Size collageExportSize(double ratio, int longSide) => ratio >= 1
    ? Size(longSide.toDouble(), (longSide / ratio).roundToDouble())
    : Size((longSide * ratio).roundToDouble(), longSide.toDouble());

@visibleForTesting
List<Rect> collageExportCellRects(CollageState state, Size canvas) => [
  for (final cell in collageSceneOf(state, canvas).cells)
    _onWholePixels(cell.rect),
];

Rect _onWholePixels(Rect r) => Rect.fromLTRB(
  r.left.roundToDouble(),
  r.top.roundToDouble(),
  r.right.roundToDouble(),
  r.bottom.roundToDouble(),
);

int collageFirstAsk(Size cell, double zoom) {
  final shape = cell.width >= cell.height
      ? _firstAskShape.flipped
      : _firstAskShape;
  final need = shape.longestSide * _blowUp(shape, cell, zoom: zoom);
  return math.min(collageMaxOriginalSide, math.max(1, need.ceil()));
}

double _blowUp(
  Size image,
  Size cell, {
  required double zoom,
  Offset focus = const Offset(0.5, 0.5),
}) {
  final shown = collagePhotoSourceRect(
    image: image,
    cell: cell,
    focus: focus,
    zoom: zoom,
  );
  if (shown.isEmpty) return 0;
  return math.max(cell.width / shown.width, cell.height / shown.height);
}

Future<ui.Image> renderCollage(
  CollageState state,
  CollagePhotoSource source, {
  int longSide = 4096,
}) async {
  final size = collageExportSize(state.ratio, longSide);
  if (state.style.isLook) return renderCollageLook(state, source, size);
  return renderCollageScene(collageSceneOf(state, size), state.photos, source);
}

Future<ui.Image> renderCollageLook(
  CollageState state,
  CollagePhotoSource source,
  Size size,
) async {
  final unit = size.width / collageBoardWidth;
  final scene = collageSceneOf(state, size / unit);
  final pictures = <CollagePiecePicture>[];
  try {
    for (final (i, cell) in scene.cells.indexed) {
      final photo = state.photos[i];
      final box = cell.rect.size * unit;
      final whole =
          Offset.zero &
          Size(box.width.ceilToDouble(), box.height.ceilToDouble());
      final image = await _load(source, photo, whole.size);
      final ui.Image tile;
      try {
        tile = await _drawTile(image, photo, CollageCell(whole), whole);
      } finally {
        image.dispose();
      }
      try {
        final picture = await CollageRive.picture(tile);
        if (picture == null) throw StateError("Could not read photo $i");
        pictures.add((
          picture: picture,
          placement: (
            offset: Offset.zero,
            angle: 0,
            scale: math.max(
              cell.rect.width / tile.width,
              cell.rect.height / tile.height,
            ),
          ),
        ));
      } finally {
        tile.dispose();
      }
    }
    final board = await renderCollageBoard(scene, size, pictures);
    try {
      return await _toImage(size, (canvas) {
        canvas.drawImage(board, Offset.zero, Paint());
        _drawWords(canvas, collageSceneOf(state, size));
      });
    } finally {
      board.dispose();
    }
  } finally {
    for (final (:picture, placement: _) in pictures) {
      picture.dispose();
    }
  }
}

Future<ui.Image> renderCollageScene(
  CollageScene scene,
  List<CollagePhoto> photos,
  CollagePhotoSource source,
) async {
  if (photos.length != scene.cells.length) {
    throw StateError("${photos.length} photos for ${scene.cells.length} cells");
  }
  final tiles = <_Tile>[];
  try {
    for (final (i, cell) in scene.cells.indexed) {
      final photo = photos[i];
      final rect = _onWholePixels(cell.rect);
      if (rect.width < 1 || rect.height < 1) continue;
      final image = await _load(source, photo, rect.size);
      try {
        tiles.add((
          topLeft: rect.topLeft,
          image: await _drawTile(image, photo, cell, rect),
        ));
      } finally {
        image.dispose();
      }
    }
    return await _toImage(scene.size, (canvas) {
      canvas.drawRect(
        Offset.zero & scene.size,
        Paint()..color = scene.frame.color,
      );
      for (final tile in tiles) {
        canvas.drawImage(tile.image, tile.topLeft, Paint());
      }
      _drawWords(canvas, scene);
    });
  } finally {
    for (final tile in tiles) {
      tile.image.dispose();
    }
  }
}

typedef _Tile = ({Offset topLeft, ui.Image image});

void _drawWords(Canvas canvas, CollageScene scene) {
  canvas
    ..save()
    ..clipRRect(
      RRect.fromRectAndRadius(
        Offset.zero & scene.size,
        Radius.circular(scene.radius),
      ),
    );
  for (final word in scene.words) {
    canvas
      ..save()
      ..translate(
        word.center.dx * scene.size.width,
        word.center.dy * scene.size.height,
      )
      ..rotate(word.angle * math.pi / 180);
    paintCollageWord(canvas, word, scene.size.width);
    canvas.restore();
  }
  canvas.restore();
}

Size _standing(ui.Image image, CollagePhoto photo) {
  final size = Size(image.width.toDouble(), image.height.toDouble());
  return photo.isSideways ? size.flipped : size;
}

Future<ui.Image> _load(
  CollagePhotoSource source,
  CollagePhoto photo,
  Size cell,
) async {
  final asked = collageFirstAsk(cell, photo.zoom);
  final image = await source.original(photo.key, maxSide: asked);
  final longest = math.max(image.width, image.height);
  final stretch = _blowUp(
    _standing(image, photo),
    cell,
    zoom: photo.zoom,
    focus: photo.focus,
  );
  final hasMore = longest >= asked - 1 && asked < collageMaxOriginalSide;
  if (stretch <= 1 || !hasMore) return image;
  image.dispose();
  return source.original(
    photo.key,
    maxSide: math.min(collageMaxOriginalSide, (longest * stretch).ceil() + 2),
  );
}

Future<ui.Image> _drawTile(
  ui.Image image,
  CollagePhoto photo,
  CollageCell cell,
  Rect rect,
) {
  final standing = _standing(image, photo);
  final shown = collagePhotoSourceRect(
    image: standing,
    cell: rect.size,
    focus: photo.focus,
    zoom: photo.zoom,
  );
  final turns = photo.turns % 4;
  final box = Offset.zero & rect.size;
  final center = box.center;
  return _toImage(rect.size, (canvas) {
    if (cell.corners != BorderRadius.zero) {
      canvas.clipRRect(cell.corners.toRRect(box));
    }
    canvas
      ..translate(center.dx, center.dy)
      ..rotate(turns * math.pi / 2)
      ..translate(-center.dx, -center.dy)
      ..drawImageRect(
        image,
        _beforeTurns(shown, standing, turns),
        photo.isSideways
            ? Rect.fromCenter(
                center: center,
                width: box.height,
                height: box.width,
              )
            : box,
        Paint()..filterQuality = FilterQuality.high,
      );
  });
}

Rect _beforeTurns(Rect shown, Size standing, int turns) => switch (turns) {
  1 => Rect.fromLTRB(
    shown.top,
    standing.width - shown.right,
    shown.bottom,
    standing.width - shown.left,
  ),
  2 => Rect.fromLTRB(
    standing.width - shown.right,
    standing.height - shown.bottom,
    standing.width - shown.left,
    standing.height - shown.top,
  ),
  3 => Rect.fromLTRB(
    standing.height - shown.bottom,
    shown.left,
    standing.height - shown.top,
    shown.right,
  ),
  _ => shown,
};

Future<ui.Image> _toImage(Size size, void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder, Offset.zero & size));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(size.width.round(), size.height.round());
  } finally {
    picture.dispose();
  }
}

Future<Uint8List> encodeCollageJpeg(ui.Image image) async {
  final width = image.width;
  final height = image.height;
  final ByteData? png;
  try {
    png = await image.toByteData(format: ui.ImageByteFormat.png);
  } finally {
    image.dispose();
  }
  if (png == null) {
    throw StateError("Could not read the collage picture");
  }
  return FlutterImageCompress.compressWithList(
    png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
    minWidth: width,
    minHeight: height,
    quality: 95,
    format: CompressFormat.jpeg,
  );
}
