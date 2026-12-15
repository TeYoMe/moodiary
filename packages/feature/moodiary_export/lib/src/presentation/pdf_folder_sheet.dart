import 'package:flutter/services.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:mui/mui.dart';

import '../data/pdf_native.dart';

/// 文件夹设置结果：`folder` 为 null 表示恢复默认位置。
class PdfFolderResult {
  final PdfFolder? folder;

  const PdfFolderResult(this.folder);
}

/// 弹出「选择文件夹 / 恢复默认位置」底部菜单；取消返回 null。
Future<PdfFolderResult?> showPdfFolderPicker(BuildContext context) async {
  final l10n = context.l10n;
  final choice = await MSheet.picker<int>(
    context,
    title: l10n.export.pdfSaveFolder,
    icon: LucideIcons.folderOpen,
    options: [
      MSheetOption(
        value: 0,
        label: l10n.export.pdfFolderChoose,
        icon: LucideIcons.folderOpen,
      ),
      MSheetOption(
        value: 1,
        label: l10n.export.pdfFolderReset,
        icon: LucideIcons.rotateCcw,
      ),
    ],
  );
  if (choice == null || !context.mounted) return null;
  if (choice == 1) {
    PdfNative.resetFolder();
    return const PdfFolderResult(null);
  }
  try {
    final picked = await PdfNative.pickFolder();
    if (!context.mounted) return null;
    if (picked == null) return null;
    toast.success(message: l10n.export.pdfFolderChanged(folder: picked.label));
    return PdfFolderResult(picked);
  } on PlatformException catch (e) {
    if (context.mounted) {
      toast.error(
        message: l10n.export.pdfFolderPickFailed(error: e.message ?? e.code),
      );
    }
    return null;
  } catch (e) {
    if (context.mounted) {
      toast.error(message: l10n.export.pdfFolderPickFailed(error: '$e'));
    }
    return null;
  }
}
