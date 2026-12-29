import "dart:async";
import "dart:io";
import "dart:math" as math;

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_pure_utils/ente_pure_utils.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/services.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/db/files_db.dart";
import "package:photos/events/local_photos_updated_event.dart";
import "package:photos/models/file/dummy_file.dart";
import "package:photos/models/file/file.dart";
import "package:photos/models/file/file_type.dart";
import "package:photos/models/file_load_result.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/module/metadata/local_file.dart";
import "package:photos/services/search_service.dart";
import "package:photos/services/sync/sync_service.dart";
import "package:photos/theme/colors.dart";
import "package:photos/ui/common/photo_library_add_permission.dart";
import "package:photos/ui/components/buttons/button_widget.dart";
import "package:photos/ui/notification/toast.dart";
import "package:photos/ui/tools/collage/editor/collage_editor_page.dart";
import "package:photos/ui/tools/collage/editor/collage_ente_source.dart";
import "package:photos/ui/tools/collage/editor/collage_export.dart";
import "package:photos/ui/tools/collage/editor/collage_model.dart";
import "package:photos/ui/viewer/file/detail_page.dart";
import "package:photos/ui/viewer/gallery/gallery.dart";
import "package:photos/ui/viewer/gallery/state/gallery_files_inherited_widget.dart";
import "package:photos/utils/dialog_util.dart";

const String _collageFolder = "ente Collages";

Future<bool?> openCollageEditor(BuildContext context, List<EnteFile> files) {
  return routeToPage<bool>(context, _CollageEditor(files));
}

class _CollageEditor extends StatefulWidget {
  const _CollageEditor(this.files);

  final List<EnteFile> files;

  @override
  State<_CollageEditor> createState() => _CollageEditorState();
}

class _CollageEditorState extends State<_CollageEditor> {
  final _logger = Logger("CollageEditor");
  final _source = EnteCollagePhotoSource();

  late Set<EnteFile> _inCollage = {...widget.files};

  bool _busy = false;

  Future<Uint8List> _jpeg(CollageState state) async {
    _source.lowQuality.clear();
    return encodeCollageJpeg(await renderCollage(state, _source));
  }

  Future<void> _save(CollageState state) async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await ensurePhotoLibraryAddPermission(context)) return;
      if (!mounted || !_isOpen) return;

      final l10n = context.strings;
      final dialog = createProgressDialog(context, l10n.saving);
      await dialog.show();

      bool hasStoppedChangeNotify = false;

      try {
        final bytes = await _jpeg(state);
        final fileName =
            "ente_collage_${DateTime.now().microsecondsSinceEpoch}.jpeg";
        await PhotoManager.stopChangeNotify();
        hasStoppedChangeNotify = true;
        final newAsset = await _addToGallery(bytes, fileName);
        final newFile = newAsset == null ? null : await _addToEnte(newAsset);
        SyncService.instance.sync().ignore();
        await dialog.hide();
        if (!mounted) return;
        if (_source.lowQuality.isEmpty) {
          showShortToast(context, l10n.collageSaved);
        } else {
          showToast(context, l10n.collageSavedLowQuality);
        }
        _leave(newFile);
      } catch (e, s) {
        _logger.severe("Failed to create collage", e, s);
        await dialog.hide();
        if (mounted) showShortToast(context, l10n.somethingWentWrong);
      } finally {
        if (hasStoppedChangeNotify) {
          try {
            await PhotoManager.startChangeNotify();
          } catch (e, s) {
            _logger.warning("Could not listen to the gallery again", e, s);
          }
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<AssetEntity?> _addToGallery(Uint8List bytes, String fileName) async {
    try {
      return await PhotoManager.editor.saveImage(
        bytes,
        filename: fileName,
        relativePath: _collageFolder,
      );
    } catch (e) {
      if (Platform.isAndroid) {
        return PhotoManager.editor.saveImage(bytes, filename: fileName);
      }
      if (e is PlatformException && e.code == "UnknownException") return null;
      rethrow;
    }
  }

  Future<EnteFile?> _addToEnte(AssetEntity asset) async {
    try {
      final file = fileFromAsset(_collageFolder, asset);
      file.generatedID = await FilesDB.instance.insertAndGetId(file);
      Bus.instance.fire(LocalPhotosUpdatedEvent([file], source: "collageSave"));
      return file;
    } catch (e, s) {
      _logger.severe("Saved a collage but could not add it to Ente", e, s);
      return null;
    }
  }

  bool get _isOpen => ModalRoute.of(context)?.isActive ?? false;

  void _leave(EnteFile? saved) {
    if (!mounted || !_isOpen) return;
    final route = ModalRoute.of(context)!;
    if (!route.isCurrent) {
      Navigator.of(context).popUntil((other) => other == route);
    }
    if (saved == null) {
      Navigator.of(context).pop(true);
      return;
    }
    replacePage(
      context,
      DetailPage(DetailPageConfiguration([saved], 0, "collage")),
      result: true,
    );
  }

  Future<bool> _confirmDiscard(BuildContext context) async {
    final l10n = context.strings;
    final result = await showChoiceActionSheet(
      context,
      title: l10n.discardEditsQuestion,
      body: l10n.doYouWantToDiscardTheEditsYouHaveMade,
      firstButtonLabel: l10n.yesDiscardChanges,
      secondButtonLabel: l10n.no,
      isCritical: true,
    );
    return result?.action == ButtonAction.first;
  }

  Future<List<Object>> _pickPhotos(int most) {
    return showCollagePhotoPicker(context, most: most, exclude: _inCollage);
  }

  @override
  Widget build(BuildContext context) {
    return CollageEditorPage(
      photoKeys: widget.files,
      source: _source,
      onSave: _save,
      onPickPhotos: _pickPhotos,
      onConfirmDiscard: _confirmDiscard,
      onChanged: (state) => _inCollage = {
        for (final photo in state.photos) photo.key as EnteFile,
      },
    );
  }
}

Future<List<EnteFile>> showCollagePhotoPicker(
  BuildContext context, {
  required int most,
  Set<EnteFile> exclude = const {},
}) async {
  final picked = await showBottomSheetComponent<List<EnteFile>>(
    context: context,
    barrierColor: backdropFaintDark,
    enableDrag: most == 1,
    builder: (context) =>
        _CollagePhotoPickerSheet(most: most, exclude: exclude),
  );
  return picked ?? const [];
}

class _CollagePhotoPickerSheet extends StatefulWidget {
  const _CollagePhotoPickerSheet({required this.most, required this.exclude});

  final int most;
  final Set<EnteFile> exclude;

  @override
  State<_CollagePhotoPickerSheet> createState() =>
      _CollagePhotoPickerSheetState();
}

class _CollagePhotoPickerSheetState extends State<_CollagePhotoPickerSheet> {
  late final _selectedFiles = CollagePickedPhotos(
    widget.most,
    onFull: () => showShortToast(
      context,
      context.strings.ritualPhotoLimit(maxPhotos: widget.most),
    ),
  );

  late final Set<int> _excludedUploadIDs = {
    for (final file in widget.exclude) ?file.uploadedFileID,
  };
  late final Set<String> _excludedLocalIDs = {
    for (final file in widget.exclude) ?file.localID,
  };

  bool _isInCollage(EnteFile file) =>
      _excludedUploadIDs.contains(file.uploadedFileID) ||
      _excludedLocalIDs.contains(file.localID) ||
      widget.exclude.contains(file);

  int _fingers = 0;

  @override
  void dispose() {
    _selectedFiles.dispose();
    super.dispose();
  }

  Future<FileLoadResult> _load(
    int creationStartTime,
    int creationEndTime, {
    int? limit,
    bool? asc,
  }) async {
    final files = await SearchService.instance
        .getAllFilesForContactPhotoPicker();
    return FileLoadResult([
      for (final file in files)
        if ((file.fileType == FileType.image ||
                file.fileType == FileType.livePhoto) &&
            !_isInCollage(file))
          file,
    ], false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.strings;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final sheetHeight = math.min(screenHeight * 0.78, screenHeight - 80);

    return SizedBox(
      height: sheetHeight,
      child: BottomSheetComponent(
        header: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
          child: SizedBox(
            height: 38,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.most > 1 ? l10n.addPhotos : l10n.photos,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyles.h2.copyWith(
                      color: context.componentColors.textBase,
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.md),
                IconButtonComponent(
                  tooltip: l10n.close,
                  variant: IconButtonComponentVariant.circular,
                  shouldSurfaceExecutionStates: false,
                  icon: const HugeIcon(
                    icon: HugeIcons.strokeRoundedCancel01,
                    size: IconSizes.small,
                  ),
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
        showCloseButton: false,
        padding: const EdgeInsets.symmetric(vertical: Spacing.xl),
        content: Expanded(
          child: GalleryFilesState(
            child: Listener(
              onPointerDown: (_) {
                if (_fingers++ == 0) _selectedFiles.startTouch();
              },
              onPointerUp: (_) => _fingers--,
              onPointerCancel: (_) => _fingers--,
              child: Gallery(
                asyncLoader: _load,
                tagPrefix: "pick_collage_photo_gallery",
                selectedFiles: _selectedFiles,
                limitSelectionToOne: widget.most == 1,
                inSelectionMode: widget.most > 1,
                showSelectAll: false,
                disablePinnedGroupHeader: true,
                disableVerticalPaddingForScrollbar: true,
              ),
            ),
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: _selectedFiles,
            builder: (context, _) {
              final count = _selectedFiles.files.length;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
                child: ButtonComponent(
                  label: widget.most == 1
                      ? l10n.useSelectedPhoto
                      : count == 0
                      ? l10n.add
                      : "${l10n.add} ($count)",
                  isDisabled: count == 0,
                  shouldSurfaceExecutionStates: false,
                  onTap: count == 0
                      ? null
                      : () => Navigator.pop(
                          context,
                          _selectedFiles.files.toList(),
                        ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class CollagePickedPhotos extends SelectedFiles {
  CollagePickedPhotos(this.most, {this.onFull}) : super(dedupeByUploadID: true);

  final int most;

  final void Function()? onFull;

  bool _isSwipeTold = false;

  final _before = SelectedFiles(dedupeByUploadID: true);
  bool? _isSwipePicking;

  @override
  void dispose() {
    _before.dispose();
    super.dispose();
  }

  void startTouch() {
    _before.files
      ..clear()
      ..addAll(files);
    _isSwipePicking = null;
    _isSwipeTold = false;
  }

  @override
  void toggleSelection(EnteFile fileToToggle) {
    if (files.length >= most &&
        fileToToggle is! DummyFile &&
        !isFileSelected(fileToToggle)) {
      onFull?.call();
      return;
    }
    _isSwipeTold = false;
    super.toggleSelection(fileToToggle);
  }

  @override
  void selectAll(Set<EnteFile> filesToSelect) {
    _isSwipePicking ??= true;
    if (!_isSwipePicking!) {
      super.selectAll(filesToSelect.where(_before.isFileSelected).toSet());
      return;
    }
    final added = <EnteFile>{};
    var isFull = false;
    for (final file in filesToSelect) {
      if (file is DummyFile || isFileSelected(file)) continue;
      isFull = files.length + added.length >= most;
      if (isFull) break;
      added.add(file);
    }
    if (added.isNotEmpty) super.selectAll(added);
    if (isFull && !_isSwipeTold) {
      _isSwipeTold = true;
      onFull?.call();
    }
  }

  @override
  void unSelectAll(Set<EnteFile> filesToUnselect, {bool skipNotify = false}) {
    _isSwipePicking ??= false;
    super.unSelectAll(
      _isSwipePicking!
          ? filesToUnselect.where((f) => !_before.isFileSelected(f)).toSet()
          : filesToUnselect,
      skipNotify: skipNotify,
    );
  }
}
