import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:mui/mui.dart';

class NotebookPickResult {
  final bool changed;
  final String? notebookId;
  final bool manage;

  const NotebookPickResult({
    required this.changed,
    this.notebookId,
    this.manage = false,
  });
}

/// 编辑页「选择日记本」弹窗。
class NotebookPickerSheet extends StatelessWidget {
  final String? currentNotebookId;

  const NotebookPickerSheet({super.key, required this.currentNotebookId});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: NotebookStore.instance,
      builder: (context, _) {
        final notebooks = NotebookStore.instance.notebooks;
        return MSheetScaffold<NotebookPickResult>(
          title: l10n.diary.notebookPickTitle,
          icon: LucideIcons.bookText,
          actions: [MAction(label: l10n.common.cancel)],
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              MSheetOptionTile<String?>(
                option: MSheetOption<String?>(
                  value: null,
                  label: l10n.diary.notebookPickNone,
                ),
                selected: currentNotebookId == null,
                onTap: () => Navigator.of(context).pop(
                  NotebookPickResult(
                    changed: currentNotebookId != null,
                    notebookId: null,
                  ),
                ),
              ),
              for (final notebook in notebooks)
                MSheetOptionTile<String?>(
                  option: MSheetOption<String?>(
                    value: notebook.id,
                    label: notebook.name,
                  ),
                  selected: currentNotebookId == notebook.id,
                  onTap: () => Navigator.of(context).pop(
                    NotebookPickResult(
                      changed: currentNotebookId != notebook.id,
                      notebookId: notebook.id,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => Navigator.of(context).pop(
                  const NotebookPickResult(changed: false, manage: true),
                ),
                icon: const Icon(LucideIcons.squarePen),
                label: Text(l10n.diary.notebookManage),
              ),
            ],
          ),
        );
      },
    );
  }

  static Future<NotebookPickResult?> show({
    required BuildContext context,
    required String? currentNotebookId,
  }) {
    return MSheet.show<NotebookPickResult>(
      context,
      builder: (_) => NotebookPickerSheet(currentNotebookId: currentNotebookId),
    );
  }
}
