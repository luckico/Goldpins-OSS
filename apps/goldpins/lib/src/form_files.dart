// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'export_file.dart';
import 'form_labels.dart';
import 'icons.dart';
import 'theme.dart';

/// A button of an engine form (K-31): fill, clear, move a battle pass...
class FormActionSpec {
  FormActionSpec(Map<String, Object?> j)
    : id = j['id'] as String,
      label = j['label'] as String,
      text = j['text'] as String?,
      confirm = j['confirm'] == true;

  final String id;
  final String label;
  final String? text;
  final bool confirm;
}

/// A file an engine form section holds (K-31): a recording, a download, a picture.
class FormFileSpec {
  FormFileSpec(Map<String, Object?> j)
    : id = j['id'] as String,
      label = j['label'] as String,
      text = j['text'] as String?,
      name = j['name'] as String,
      extension = j['extension'] as String,
      readOnly = j['readonly'] == true,
      empty = j['empty'] == true,
      imageWidth = (j['image_width'] as num?)?.toInt(),
      imageHeight = (j['image_height'] as num?)?.toInt();

  final String id;
  final String label;
  final String? text;
  final String name;
  final String extension;
  final bool readOnly;
  final bool empty;
  final int? imageWidth;
  final int? imageHeight;

  bool get isImage => imageWidth != null && imageHeight != null;
}

/// What a page offers for buttons and files of its form; null parts hide the controls.
class FormFileHandlers {
  const FormFileHandlers({this.act, this.export, this.import, this.importImage});

  /// Runs a button; returns the new form, or null when refused.
  final Future<Map<String, Object?>?> Function(String action)? act;

  /// `{name, extension, data}` plus `{width, height, rgba}` for pictures (base64).
  final Future<Map<String, Object?>> Function(String file)? export;
  final Future<Map<String, Object?>?> Function(String file, Uint8List data)? import;
  final Future<Map<String, Object?>?> Function(String file, Uint8List rgba, int width, int height)? importImage;
}

Future<bool> _confirm(BuildContext context, String what) async {
  final l10n = AppLocalizations.of(context);
  final p = GoldpinsPalette.of(context);
  final ok = await showGoldpinsDialog<bool>(
    context: context,
    content: Text(l10n.formActionConfirm(what), style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.4)),
    actions: [
      GoldpinsButton(
        label: l10n.cancel,
        variant: GoldpinsButtonVariant.ghost,
        size: GoldpinsControlSize.sm,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      GoldpinsButton(
        label: what,
        variant: GoldpinsButtonVariant.danger,
        size: GoldpinsControlSize.sm,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  return ok == true;
}

/// A row of form buttons. [onDone] receives the form the engine returns.
class FormActionsRow extends StatelessWidget {
  const FormActionsRow({
    super.key,
    required this.actions,
    required this.handlers,
    required this.enabled,
    required this.onDone,
  });

  final List<FormActionSpec> actions;
  final FormFileHandlers handlers;
  final bool enabled;
  final void Function(Map<String, Object?> form) onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final act = handlers.act;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final a in actions)
            GoldpinsButton(
              label: fieldLabel(l10n, a.label, a.text),
              variant: a.confirm ? GoldpinsButtonVariant.danger : GoldpinsButtonVariant.secondary,
              size: GoldpinsControlSize.sm,
              onPressed: !enabled || act == null
                  ? null
                  : () async {
                      final label = fieldLabel(l10n, a.label, a.text);
                      if (a.confirm && !await _confirm(context, label)) return;
                      final r = await act(a.id);
                      if (r != null) onDone(r);
                    },
            ),
        ],
      ),
    );
  }
}

/// One file of a form section: name, export and import, and a preview for pictures.
class FormFileRow extends StatefulWidget {
  const FormFileRow({
    super.key,
    required this.file,
    required this.handlers,
    required this.enabled,
    required this.onDone,
    this.revision = 0,
  });

  final FormFileSpec file;
  final FormFileHandlers handlers;
  final bool enabled;
  final void Function(Map<String, Object?> form) onDone;

  /// Reload the preview when this changes.
  final int revision;

  @override
  State<FormFileRow> createState() => _FormFileRowState();
}

class _FormFileRowState extends State<FormFileRow> {
  ui.Image? _image;
  Uint8List? _rgba;

  @override
  void initState() {
    super.initState();
    if (widget.file.isImage) _loadPreview();
  }

  @override
  void didUpdateWidget(covariant FormFileRow old) {
    super.didUpdateWidget(old);
    if (widget.file.isImage && old.revision != widget.revision) _loadPreview();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    final export = widget.handlers.export;
    if (export == null) return;
    try {
      final res = await export(widget.file.id);
      final rgba = base64Decode(res['rgba'] as String);
      final img = await rgbaToImage(rgba, res['width'] as int, res['height'] as int);
      if (!mounted) {
        img.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = img;
        _rgba = rgba;
      });
    } on Object catch (e) {
      debugPrint('file preview failed: ${e.runtimeType}');
    }
  }

  String _fileName(String ext) {
    final base = widget.file.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return ext.isEmpty ? base : '$base.${ext.startsWith('.') ? ext.substring(1) : ext}';
  }

  Future<void> _export({bool picture = false}) async {
    final export = widget.handlers.export;
    if (export == null) return;
    try {
      final res = await export(widget.file.id);
      Uint8List bytes;
      String name;
      if (picture) {
        final img = await rgbaToImage(base64Decode(res['rgba'] as String), res['width'] as int, res['height'] as int);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        if (png == null) return;
        bytes = png.buffer.asUint8List();
        name = _fileName('png');
      } else {
        bytes = base64Decode(res['data'] as String);
        name = _fileName(res['extension'] as String? ?? widget.file.extension);
      }
      await exportBytes(name, bytes);
    } on Object catch (e) {
      debugPrint('file export failed: ${e.runtimeType}');
      if (mounted) showGoldpinsToast(context, AppLocalizations.of(context).errorWriteFailed, isError: true);
    }
  }

  Future<void> _import({bool picture = false}) async {
    const anyFile = XTypeGroup(label: 'File', uniformTypeIdentifiers: ['public.data'], mimeTypes: ['*/*']);
    const images = XTypeGroup(label: 'PNG', extensions: ['png'], uniformTypeIdentifiers: ['public.png'], mimeTypes: ['image/png']);
    final file = await openFile(acceptedTypeGroups: [picture ? images : anyFile]);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    Map<String, Object?>? r;
    if (picture) {
      final decoded = await decodeToRgba(bytes);
      if (decoded == null || !mounted) return;
      final importImage = widget.handlers.importImage;
      if (importImage == null) return;
      r = await importImage(widget.file.id, decoded.$1, decoded.$2, decoded.$3);
    } else {
      final import = widget.handlers.import;
      if (import == null) return;
      r = await import(widget.file.id, bytes);
    }
    if (r != null && mounted) {
      widget.onDone(r);
      if (widget.file.isImage) _loadPreview();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = GoldpinsPalette.of(context);
    final f = widget.file;
    final canImport = widget.enabled && !f.readOnly;
    final title = fieldLabel(l10n, f.label, f.text);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(f.isImage ? GoldpinsIcons.data : GoldpinsIcons.file, size: 15, color: p.inkMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 13, color: p.ink)),
                    if (f.empty) Text(l10n.formFileEmpty, style: TextStyle(fontSize: 11.5, color: p.inkMuted)),
                  ],
                ),
              ),
              if (f.isImage) ...[
                GoldpinsButton(
                  label: l10n.formExportPicture,
                  icon: GoldpinsIcons.export,
                  size: GoldpinsControlSize.sm,
                  variant: GoldpinsButtonVariant.ghost,
                  onPressed: () => _export(picture: true),
                ),
                if (canImport) ...[
                  const SizedBox(width: 4),
                  GoldpinsButton(
                    label: l10n.formImportPicture,
                    icon: GoldpinsIcons.download,
                    size: GoldpinsControlSize.sm,
                    variant: GoldpinsButtonVariant.ghost,
                    onPressed: () => _import(picture: true),
                  ),
                ],
                const SizedBox(width: 4),
              ],
              GoldpinsButton(
                label: l10n.formExportFile,
                icon: GoldpinsIcons.export,
                size: GoldpinsControlSize.sm,
                variant: GoldpinsButtonVariant.ghost,
                iconOnly: f.isImage,
                onPressed: _export,
              ),
              if (canImport) ...[
                const SizedBox(width: 4),
                GoldpinsButton(
                  label: l10n.formImportFile,
                  icon: GoldpinsIcons.download,
                  size: GoldpinsControlSize.sm,
                  variant: GoldpinsButtonVariant.ghost,
                  iconOnly: f.isImage,
                  onPressed: _import,
                ),
              ],
            ],
          ),
          if (f.isImage && _image != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: f.imageWidth!.toDouble(),
                  height: f.imageHeight!.toDouble(),
                  child: RawImage(image: _image, filterQuality: FilterQuality.none, key: ValueKey(_rgba?.length)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// RGBA pixels as an image.
Future<ui.Image> rgbaToImage(Uint8List rgba, int width, int height) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final desc = ui.ImageDescriptor.raw(buffer, width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

/// A picture file (PNG and the other formats the system decodes) as RGBA pixels; null when it cannot be read.
Future<(Uint8List, int, int)?> decodeToRgba(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final img = frame.image;
    final data = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final w = img.width, h = img.height;
    img.dispose();
    if (data == null) return null;
    return (data.buffer.asUint8List(), w, h);
  } on Object catch (e) {
    debugPrint('picture decode failed: ${e.runtimeType}');
    return null;
  }
}
