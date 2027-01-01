import "dart:async";
import "dart:math" as math;
import "dart:ui" as ui;

import "package:flutter/widgets.dart";
import "package:photos/ui/tools/collage/editor/collage_geometry.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";

const Duration collageGlide = Duration(milliseconds: 320);
const Curve collageGlideCurve = Cubic(0.32, 0.72, 0, 1);

class CollagePictureLink {
  ({CollagePlacement placement, Size image})? Function()? turning;
}

class CollagePhotoView extends StatefulWidget {
  const CollagePhotoView({
    required this.photo,
    required this.source,
    this.placeholder = const Color(0x00000000),
    this.onImageSize,
    this.onImage,
    this.link,
    this.isHidden = false,
    super.key,
  });

  final CollagePhoto photo;
  final CollagePhotoSource source;

  final Color placeholder;

  final ValueChanged<Size>? onImageSize;

  final ValueChanged<ui.Image>? onImage;

  final CollagePictureLink? link;

  final bool isHidden;

  @override
  State<CollagePhotoView> createState() => _CollagePhotoViewState();
}

class _CollagePhotoViewState extends State<CollagePhotoView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: collageGlide,
    value: 1,
  );

  CollagePlacement? _turnFrom;

  Size _box = Size.zero;

  StreamSubscription<ImageProvider>? _providers;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _info;
  int _askedFor = 0;

  @override
  void initState() {
    super.initState();
    widget.link?.turning = _turning;
  }

  ({CollagePlacement placement, Size image})? _turning() {
    final image = _info?.image;
    if (image == null || _turnFrom == null || !_turn.isAnimating) return null;
    final size = _sizeOf(image);
    return (placement: _placementOf(widget.photo, size, _box), image: size);
  }

  @override
  void didUpdateWidget(CollagePhotoView old) {
    super.didUpdateWidget(old);
    if (old.link != widget.link) widget.link?.turning = _turning;
    if (old.photo.key == widget.photo.key &&
        old.photo.turns != widget.photo.turns) {
      final image = _info?.image;
      if (image != null && !_box.isEmpty) {
        _turnFrom = _placementOf(old.photo, _sizeOf(image), _box);
        _turn.forward(from: 0);
      }
    }
    if (old.photo.key != widget.photo.key || old.source != widget.source) {
      _askedFor = 0;
      _stop();
      _info?.dispose();
      _info = null;
      _turnFrom = null;
      _turn.value = 1;
    }
  }

  static Size _sizeOf(ui.Image image) =>
      Size(image.width.toDouble(), image.height.toDouble());

  CollagePlacement _placementOf(CollagePhoto photo, Size image, Size cell) {
    final rest = collagePlacePhoto(photo, image, cell);
    final from = _turnFrom;
    if (from == null || _turn.isCompleted) return rest;
    return collageTurning(
      from,
      rest,
      photo,
      image,
      cell,
      collageGlideCurve.transform(_turn.value),
    );
  }

  void _load(Size box) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final want = ((box.longestSide * dpr * 2) / 512).ceil() * 512;
    if (want <= _askedFor) return;
    _askedFor = want;
    _providers?.cancel();
    _providers = widget.source
        .preview(widget.photo.key, longSide: want)
        .listen(_resolve, onError: (Object _, StackTrace _) {});
  }

  void _resolve(ImageProvider provider) {
    if (!mounted) return;
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      stream.removeListener(listener);
      if (identical(_stream, stream)) {
        _stream = null;
        _listener = null;
      }
      if (!mounted) {
        info.dispose();
        return;
      }
      final old = _info;
      setState(() => _info = info);
      old?.dispose();
      widget.onImageSize?.call(_sizeOf(info.image));
      widget.onImage?.call(info.image);
    }, onError: (_, _) {});
    _stream?.removeListener(_listener!);
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _stop() {
    _providers?.cancel();
    _providers = null;
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stop();
    _info?.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        if (box.isFinite && !box.isEmpty) {
          _box = box;
          _load(box);
        }
        return CustomPaint(
          size: Size.infinite,
          painter: widget.isHidden ? null : _PhotoPainter(this),
        );
      },
    );
  }
}

class _PhotoPainter extends CustomPainter {
  _PhotoPainter(this.view)
    : image = view._info?.image,
      photo = view.widget.photo,
      placeholder = view.widget.placeholder,
      super(repaint: view._turn);

  final _CollagePhotoViewState view;
  final ui.Image? image;
  final CollagePhoto photo;
  final Color placeholder;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    if (size.isEmpty) return;
    if (image == null) {
      canvas.drawRect(Offset.zero & size, Paint()..color = placeholder);
      return;
    }
    final imageSize = _CollagePhotoViewState._sizeOf(image);
    final at = view._placementOf(photo, imageSize, size);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2 + at.offset.dx, size.height / 2 + at.offset.dy)
      ..rotate(at.angle * math.pi / 180)
      ..scale(at.scale)
      ..drawImage(
        image,
        Offset(-imageSize.width / 2, -imageSize.height / 2),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_PhotoPainter old) =>
      old.image != image ||
      old.photo != photo ||
      old.placeholder != placeholder;
}
