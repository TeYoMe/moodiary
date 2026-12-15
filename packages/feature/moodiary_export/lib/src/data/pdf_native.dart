import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

/// 用户选定的 PDF 保存文件夹（Android SAF 目录树）。
class PdfFolder {
  final String uri;

  final String label;

  const PdfFolder({required this.uri, required this.label});
}

class SavedPdf {
  final String path;

  const SavedPdf(this.path);
}

/// PDF 预览与本地保存的原生桥（Android：PdfRenderer + SAF + MediaStore）。
abstract final class PdfNative {
  static const MethodChannel _channel = MethodChannel(
    'cn.yooss.moodiary/pdf_export',
  );

  static bool get supported => Platform.isAndroid;

  static Future<int> pageCount(String path) async {
    final count = await _channel.invokeMethod<int>('pdfPageCount', {
      'path': path,
    });
    return count ?? 0;
  }

  static Future<Uint8List?> renderPage(String path, int index, int widthPx) {
    return _channel.invokeMethod<Uint8List>('renderPdfPage', {
      'path': path,
      'index': index,
      'width': widthPx,
    });
  }

  /// 当前已设置的保存文件夹；未设置时返回 null，表示使用默认位置。
  static PdfFolder? get savedFolder {
    final uri = MoodiaryKVs.pdfExportFolderUri.get() ?? '';
    if (uri.isEmpty) return null;
    final label = MoodiaryKVs.pdfExportFolderLabel.get() ?? '';
    return PdfFolder(uri: uri, label: label.isEmpty ? uri : label);
  }

  /// 打开系统文件夹选择器；用户取消时返回 null。选中后立即持久化。
  static Future<PdfFolder?> pickFolder() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'pickFolder',
    );
    if (raw == null) return null;
    final uri = raw['uri'] as String? ?? '';
    if (uri.isEmpty) return null;
    final label = raw['label'] as String? ?? '';
    final folder = PdfFolder(uri: uri, label: label.isEmpty ? uri : label);
    MoodiaryKVs.pdfExportFolderUri.set(folder.uri);
    MoodiaryKVs.pdfExportFolderLabel.set(folder.label);
    return folder;
  }

  static void resetFolder() {
    MoodiaryKVs.pdfExportFolderUri.set('');
    MoodiaryKVs.pdfExportFolderLabel.set('');
  }

  /// 把 [sourcePath] 另存到本地：有自定义文件夹就存进去，否则存到默认的
  /// `Download/Moodiary`。返回展示给用户的保存路径。
  static Future<SavedPdf> savePdf({
    required String sourcePath,
    required String fileName,
  }) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('savePdf', {
      'sourcePath': sourcePath,
      'fileName': fileName,
      'folderUri': MoodiaryKVs.pdfExportFolderUri.get() ?? '',
    });
    final path = raw?['path'] as String? ?? '';
    if (path.isEmpty) throw const FileSystemException('保存失败');
    return SavedPdf(path);
  }
}
