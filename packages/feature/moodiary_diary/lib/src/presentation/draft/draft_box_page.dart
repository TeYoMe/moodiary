import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:mui/mui.dart';

class DraftBoxPage extends StatelessWidget {
  const DraftBoxPage({super.key});

  Future<void> _onDelete(BuildContext context, Diary diary) async {
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.diary.draftDeleteTitle,
      message: l10n.diary.draftDeleteMessage,
      confirmLabel: l10n.common.delete,
      isDestructive: true,
    );
    if (!confirmed) return;
    DraftStore.instance.remove(diary.id);
    toast.success(message: l10n.diary.draftDeleted);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.diary.draftBoxTitle)),
      body: ListenableBuilder(
        listenable: DraftStore.instance,
        builder: (context, _) {
          final drafts = DraftStore.instance.drafts;
          if (drafts.isEmpty) return const _Empty();
          return ListView.separated(
            padding: const .all(12),
            itemCount: drafts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final diary = drafts[index];
              return _DraftTile(
                diary: diary,
                onOpen: () =>
                    DiaryRoute(diaryId: diary.id, edit: true).push(context),
                onDelete: () => _onDelete(context, diary),
              );
            },
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final typo = context.theme.typography;
    return Center(
      child: Padding(
        padding: const .symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: .min,
          children: [
            Icon(LucideIcons.filePenLine, size: 48, color: colors.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              context.l10n.diary.draftBoxEmpty,
              style: typo.titleMedium.onSurface,
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.diary.draftBoxEmptyHint,
              textAlign: .center,
              style: typo.bodySmall.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _DraftTile extends StatelessWidget {
  final Diary diary;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  const _DraftTile({
    required this.diary,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final typo = context.theme.typography;
    final title = diary.title.trim().isEmpty
        ? context.l10n.diary.draftUntitled
        : diary.title.trim();
    final snippet = diary.contentText.trim().replaceAll(RegExp(r'\s+'), ' ');
    final sub = [
      TimeFormat.longDateTime(diary.lastModified),
      if (snippet.isNotEmpty) snippet,
    ].join(' · ');
    return Card.filled(
      margin: .zero,
      color: colors.surfaceContainerLow,
      clipBehavior: .antiAlias,
      child: ListTile(
        onTap: onOpen,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: .circular(13),
          ),
          child: Icon(
            LucideIcons.filePenLine,
            size: 20,
            color: colors.onSurfaceVariant,
          ),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: .ellipsis,
          style: typo.titleMedium.onSurface,
        ),
        subtitle: Text(
          sub,
          maxLines: 2,
          overflow: .ellipsis,
          style: typo.bodySmall.onSurfaceVariant,
        ),
        trailing: IconButton(
          tooltip: context.l10n.common.delete,
          icon: Icon(LucideIcons.trash2, color: colors.onSurfaceVariant),
          onPressed: onDelete,
        ),
      ),
    );
  }
}
