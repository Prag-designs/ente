import "dart:async";
import "dart:io";
import "dart:math" as math;
import "dart:ui" as ui;

import "package:connectivity_plus/connectivity_plus.dart";
import "package:flutter/foundation.dart";
import "package:flutter/widgets.dart";
import "package:flutter_image_compress/flutter_image_compress.dart";
import "package:logging/logging.dart";
import "package:photos/core/cache/thumbnail_in_memory_cache.dart";
import "package:photos/core/constants.dart";
import "package:photos/models/file/file.dart";
import "package:photos/module/download/file.dart";
import "package:photos/module/download/thumbnail.dart";
import "package:photos/module/metadata/exif.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/utils/image_util.dart";
import "package:photos/utils/ram_check_util.dart";

class EnteCollagePhotoSource implements CollagePhotoSource {
  final _logger = Logger("EnteCollagePhotoSource");

  static const int _defaultMaxPixels = 50000000;
  static const int _lowRamMaxPixels = 24000000;

  int get _maxPixels =>
      hasLessThan5GBRAM ? _lowRamMaxPixels : _defaultMaxPixels;

  final Map<EnteFile, ({int longSide, ImageProvider provider})> _sharpest =
      Map.identity();

  final Set<EnteFile> _unreadable = Set.identity();

  final Set<EnteFile> lowQuality = Set.identity();

  @override
  double? aspectOf(Object key) {
    final file = key as EnteFile;
    return file.width > 0 && file.height > 0 ? file.width / file.height : null;
  }

  @override
  Stream<ImageProvider> preview(Object key, {required int longSide}) {
    final gone = Completer<void>();
    late final StreamController<ImageProvider> pictures;
    pictures = StreamController(
      onListen: () => _load(
        key as EnteFile,
        longSide,
        pictures,
        gone,
      ).whenComplete(pictures.close),
      onCancel: gone.complete,
    );
    return pictures.stream;
  }

  Future<void> _load(
    EnteFile file,
    int longSide,
    StreamController<ImageProvider> pictures,
    Completer<void> gone,
  ) async {
    final earlier = _sharpest[file];
    final side = math.max(longSide, earlier?.longSide ?? 0);
    if (earlier != null) pictures.add(earlier.provider);
    var hasPicture = earlier != null;
    var unread = 0;

    for (var tries = 1; !gone.isCompleted; tries++) {
      final fetching = unread < _mostReads
          ? _fullFile(file)
          : Future<File?>.value();
      final thumbnail = hasPicture
          ? Future<void>.value()
          : _thumbnail(file).then((bytes) {
              if (bytes == null || hasPicture || gone.isCompleted) return;
              hasPicture = true;
              pictures.add(MemoryImage(bytes));
            });
      final onDisk = await fetching;
      if (gone.isCompleted) return;
      if (onDisk != null) {
        final provider = await _sharpProvider(file, onDisk, side);
        if (provider != null) {
          final best = _sharpest[file];
          if (best == null || best.longSide <= side) {
            _sharpest[file] = (longSide: side, provider: provider);
          }
          _unreadable.remove(file);
          hasPicture = true;
          if (!gone.isCompleted) pictures.add(provider);
          return;
        }
        unread++;
        if (unread >= _mostReads) _unreadable.add(file);
      }
      await thumbnail;
      if (gone.isCompleted) return;
      if (hasPicture && unread >= _mostReads) return;
      await _nextTry(
        onDisk == null ? tries : unread,
        gone,
        isOnDisk: onDisk != null && hasPicture,
      );
    }
  }

  Future<void> _nextTry(
    int tries,
    Completer<void> gone, {
    bool isOnDisk = false,
  }) async {
    final next = Completer<void>();
    void go() {
      if (!next.isCompleted) next.complete();
    }

    gone.future.then((_) => go()).ignore();
    final timer = Timer(_waits[math.min(tries, _waits.length) - 1], go);
    if (isOnDisk) {
      await next.future;
      timer.cancel();
      return;
    }
    var known = const {ConnectivityResult.none};
    try {
      known = (await Connectivity().checkConnectivity()).toSet();
    } catch (e) {
      _logger.warning("Could not check the connection", e);
    }
    final changes = Connectivity().onConnectivityChanged.listen((results) {
      final now = results.toSet();
      final isOnline = now.any((result) => result != ConnectivityResult.none);
      if (isOnline && !setEquals(now, known)) go();
      known = now;
    }, onError: (Object e) => _logger.warning("Lost track of the network", e));
    await next.future;
    timer.cancel();
    await changes.cancel();
  }

  static const int _mostReads = 4;

  static const List<Duration> _waits = [
    Duration(seconds: 5),
    Duration(seconds: 20),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 20),
    Duration(hours: 1),
  ];

  @override
  Future<ui.Image> original(Object key, {required int maxSide}) async {
    final file = key as EnteFile;
    final onDisk = await _fullFile(file);
    if (onDisk == null) {
      throw StateError("Could not get the full file of ${file.tag}");
    }
    final sharp = await _readOriginal(file, onDisk, maxSide);
    if (sharp != null) return sharp;
    final isReadable =
        _sharpest.containsKey(file) ||
        !_unreadable.contains(file) && !_isRaw(file);
    if (isReadable) {
      for (final wait in _savingWaits) {
        await Future<void>.delayed(wait);
        final sharp = await _readOriginal(file, onDisk, maxSide);
        if (sharp != null) return sharp;
      }
    }
    final thumbnail =
        await _thumbnail(file, isLarge: true) ?? await _thumbnail(file);
    if (thumbnail == null) {
      throw StateError("Could not decode ${file.tag}");
    }
    final image = await _decode(
      await ui.ImmutableBuffer.fromUint8List(thumbnail),
      maxSide,
    );
    if (math.max(image.width, image.height) < maxSide) lowQuality.add(file);
    return image;
  }

  static const List<Duration> _savingWaits = [
    Duration(milliseconds: 500),
    Duration(seconds: 2),
  ];

  Future<ui.Image?> _readOriginal(
    EnteFile file,
    File onDisk,
    int maxSide,
  ) async {
    if (!await _needsRotation(onDisk)) {
      try {
        return await _decode(
          await ui.ImmutableBuffer.fromFilePath(onDisk.path),
          maxSide,
        );
      } catch (e, s) {
        _logger.warning("Could not decode ${file.displayName}", e, s);
      }
    }
    final converted = await _convert(file, onDisk, maxSide);
    if (converted == null) return null;
    try {
      return await _decode(
        await ui.ImmutableBuffer.fromUint8List(converted),
        maxSide,
      );
    } catch (e, s) {
      _logger.warning("Could not decode converted ${file.tag}", e, s);
      return null;
    }
  }

  Future<Uint8List?> _thumbnail(EnteFile file, {bool isLarge = false}) async {
    final cached =
        ThumbnailInMemoryLruCache.get(file, thumbnailLargeSize) ??
        (isLarge
            ? null
            : ThumbnailInMemoryLruCache.get(file, thumbnailSmallSize));
    if (cached != null) return cached;
    try {
      return file.isRemoteOnlyFile
          ? await getThumbnailFromServer(file)
          : await getThumbnailFromLocal(
              file,
              size: thumbnailLargeSize,
              quality: 100,
            );
    } catch (e, s) {
      _logger.warning("Could not get the thumbnail of ${file.tag}", e, s);
      return null;
    }
  }

  Future<File?> _fullFile(EnteFile file) async {
    try {
      if (file.isRemoteOnlyFile) return await getFileFromServer(file);
      final local = await getFile(file);
      if (local != null && local.existsSync()) return local;
      return file.isUploaded ? await getFileFromServer(file) : null;
    } catch (e, s) {
      _logger.warning("Could not get the full file of ${file.tag}", e, s);
      return null;
    }
  }

  Future<ImageProvider?> _sharpProvider(
    EnteFile file,
    File onDisk,
    int longSide,
  ) async {
    try {
      final side = _safeSide(file.width, file.height, longSide);
      ImageProvider fitted(ImageProvider full) => ResizeImage(
        full,
        width: side,
        height: side,
        policy: ResizeImagePolicy.fit,
      );
      if (!await _needsRotation(onDisk)) {
        final provider = fitted(FileImage(onDisk));
        if (await _decodes(provider)) return provider;
      }
      final converted = await _convert(file, onDisk, side);
      if (converted == null) return null;
      final provider = fitted(MemoryImage(converted));
      return await _decodes(provider) ? provider : null;
    } catch (e, s) {
      _logger.warning("Could not make a picture of ${file.tag}", e, s);
      return null;
    }
  }

  Future<bool> _decodes(ImageProvider provider) {
    final done = Completer<bool>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        info.dispose();
        if (!done.isCompleted) done.complete(true);
        stream.removeListener(listener);
      },
      onError: (error, stack) {
        _logger.warning("Flutter could not decode a collage photo", error);
        if (!done.isCompleted) done.complete(false);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return done.future;
  }

  Future<bool> _needsRotation(File onDisk) async {
    if (!Platform.isAndroid) return false;
    final extension = onDisk.path.toLowerCase().split(".").last;
    if (!const {"heic", "heif", "hif"}.contains(extension)) return false;
    try {
      final exif = await readExifAsync(onDisk);
      return (exif["Image Orientation"]?.values.firstAsInt() ?? 1) > 1;
    } catch (e, s) {
      _logger.warning("Could not read the EXIF orientation", e, s);
      return false;
    }
  }

  bool _isRaw(EnteFile file) =>
      isRawImageExtension(file.displayName.toLowerCase().split(".").last);

  Future<Uint8List?> _convert(EnteFile file, File onDisk, int side) async {
    if (_isRaw(file)) return null;
    Directory? folder;
    try {
      folder = await Directory.systemTemp.createTemp("collage");
      final converted = await FlutterImageCompress.compressAndGetFile(
        onDisk.path,
        "${folder.path}/converted.jpg",
        minWidth: side,
        minHeight: side,
        quality: 95,
      );
      return await converted?.readAsBytes();
    } catch (e, s) {
      _logger.warning("Could not convert ${file.displayName}", e, s);
      return null;
    } finally {
      folder?.delete(recursive: true).ignore();
    }
  }

  Future<ui.Image> _decode(ui.ImmutableBuffer buffer, int maxSide) async {
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final side = _safeSide(width, height, maxSide);
        final scale = math.min(1.0, side / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  int _safeSide(int width, int height, int side) {
    if (width <= 0 || height <= 0) return side;
    final longest = math.max(width, height);
    final limit = longest * math.sqrt(_maxPixels / (width * height));
    return math.max(1, math.min(side, limit.floor()));
  }
}
