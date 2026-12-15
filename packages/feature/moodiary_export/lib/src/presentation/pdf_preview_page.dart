import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:mui/mui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/pdf_native.dart';
import 'pdf_folder_sheet.dart';

/// 导出后的 PDF 预览页：分页渲染，可保存到本地或调用系统分享发送到微信。
class PdfPreviewPage extends StatefulWidget {
  final String path;

  final String fileName;

  const PdfPreviewPage({
    super.key,
    required this.path,
    required this.fileName,
  });

  @override
  State<PdfPreviewPage> createState() => _PdfPreviewPageState();
}

class _PdfPreviewPageState extends State<PdfPreviewPage> {
  int? _pageCount;
  String? _error;
  bool _saving = false;
  PdfFolder? _folder;
  final Map<int, Uint8List> _rendered = {};

  @override
  void initState() {
    super.initState();
    _folder = PdfNative.savedFolder;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final l10n = context.l10n;
    if (!PdfNative.supported) {
      setState(() => _error = l10n.export.pdfPreviewUnsupported);
      return;
    }
    try {
      final count = await PdfNative.pageCount(widget.path);
      if (!mounted) return;
      if (count <= 0) {
        setState(
          () => _error = l10n.export.pdfPreviewFailed(error: 'empty'),
        );
        return;
      }
      setState(() => _pageCount = count);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = l10n.export.pdfPreviewFailed(
          error: e.message ?? e.code,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = l10n.export.pdfPreviewFailed(error: '$e'));
    }
  }

  Future<Uint8List?> _render(int index, int widthPx) async {
    final cached = _rendered[index];
    if (cached != null) return cached;
    final bytes = await PdfNative.renderPage(widget.path, index, widthPx);
    if (bytes != null) {
      if (_rendered.length >= 16 && !_rendered.containsKey(index)) {
        _rendered.remove(_rendered.keys.first);
      }
      _rendered[index] = bytes;
    }
    return bytes;
  }

  Future<void> _changeFolder() async {
    final result = await showPdfFolderPicker(context);
    if (result == null || !mounted) return;
    setState(() => _folder = result.folder);
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      final saved = await PdfNative.savePdf(
        sourcePath: widget.path,
        fileName: widget.fileName,
      );
      if (!mounted) return;
      toast.success(message: l10n.export.pdfSaved(path: saved.path));
    } on PlatformException catch (e) {
      if (mounted) {
        toast.error(
          message: l10n.export.pdfSaveFailed(error: e.message ?? e.code),
        );
      }
    } catch (e) {
      if (mounted) {
        toast.error(message: l10n.export.pdfSaveFailed(error: '$e'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    final l10n = context.l10n;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(widget.path, mimeType: 'application/pdf')],
          text: l10n.share.subject,
        ),
      );
    } catch (e) {
      if (mounted) {
        toast.error(message: l10n.export.pdfShareFailed(error: '$e'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.export.pdfPreviewTitle),
        actions: [
          IconButton(
            tooltip: l10n.export.pdfSaveFolder,
            icon: const Icon(LucideIcons.folderOpen),
            onPressed: _saving ? null : _changeFolder,
          ),
        ],
      ),
      body: _body(context, l10n),
      bottomNavigationBar: _bar(context, l10n),
    );
  }

  Widget _body(BuildContext context, Translations l10n) {
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: context.theme.typography.bodyMedium.onSurfaceVariant,
          ),
        ),
      );
    }
    final count = _pageCount;
    if (count == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              l10n.export.pdfPreviewLoading,
              style: context.theme.typography.bodySmall.onSurfaceVariant,
            ),
          ],
        ),
      );
    }
    final media = MediaQuery.of(context);
    final widthPx = (media.size.width * media.devicePixelRatio)
        .clamp(720.0, 1440.0)
        .round();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: count,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: _PdfPageTile(
          key: ValueKey('${widget.path}-$index-$widthPx'),
          index: index,
          total: count,
          render: () => _render(index, widthPx),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, Translations l10n) {
    final theme = context.theme;
    final folderLabel =
        _folder?.label ?? l10n.export.pdfSaveFolderDefault;
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _saving ? null : _changeFolder,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Row(
                children: [
                  const Icon(LucideIcons.folderOpen, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.export.pdfSaveLocation(folder: folderLabel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.bodySmall.onSurfaceVariant,
                    ),
                  ),
                  const Icon(LucideIcons.chevronRight, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.tonalIcon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.download, size: 18),
                    label: Text(l10n.export.pdfSaveLocal),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _share,
                    icon: const Icon(LucideIcons.send, size: 18),
                    label: Text(l10n.export.pdfSendWechat),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PdfPageTile extends StatefulWidget {
  final int index;

  final int total;

  final Future<Uint8List?> Function() render;

  const _PdfPageTile({
    super.key,
    required this.index,
    required this.total,
    required this.render,
  });

  @override
  State<_PdfPageTile> createState() => _PdfPageTileState();
}

class _PdfPageTileState extends State<_PdfPageTile> {
  late final Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.render();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: AspectRatio(
              aspectRatio: 210 / 297,
              child: FutureBuilder<Uint8List?>(
                future: _future,
                builder: (context, snapshot) {
                  final bytes = snapshot.data;
                  if (bytes != null) {
                    return Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                    );
                  }
                  if (snapshot.hasError ||
                      snapshot.connectionState == ConnectionState.done) {
                    return const Center(
                      child: Icon(LucideIcons.imageOff, color: Colors.black38),
                    );
                  }
                  return const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${widget.index + 1} / ${widget.total}',
          style: theme.typography.bodySmall.onSurfaceVariant,
        ),
      ],
    );
  }
}
