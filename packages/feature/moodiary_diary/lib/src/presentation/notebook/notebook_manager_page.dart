import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:mui/mui.dart';

class NotebookManagerPage extends StatefulWidget {
  const NotebookManagerPage({super.key});

  @override
  State<NotebookManagerPage> createState() => _NotebookManagerPageState();
}

class _NotebookManagerPageState extends State<NotebookManagerPage> {
  Future<void> _onAdd() async {
    final draft = await showNotebookEditor(
      context,
      initialName: '',
      initialColor: null,
      initialDescription: '',
    );
    if (draft == null) return;
    NotebookStore.instance.create(
      name: draft.name,
      color: draft.color,
      description: draft.description,
    );
    toast.success(message: l10n.diary.notebookCreated(name: draft.name));
  }

  Future<void> _onEdit(Notebook notebook) async {
    final draft = await showNotebookEditor(
      context,
      initialName: notebook.name,
      initialColor: notebook.color,
      initialDescription: notebook.description,
    );
    if (draft == null) return;
    NotebookStore.instance.update(
      Notebook(
        id: notebook.id,
        name: draft.name,
        color: draft.color,
        description: draft.description,
        createdAt: notebook.createdAt,
      ),
    );
    toast.success(message: l10n.diary.notebookSaved);
  }

  Future<void> _onDelete(Notebook notebook) async {
    final confirmed = await MAlert.confirm(
      context,
      title: l10n.diary.notebookDeleteTitle(name: notebook.name),
      message: l10n.diary.notebookDeleteMessage,
      confirmLabel: l10n.common.delete,
      isDestructive: true,
    );
    if (!confirmed) return;
    NotebookStore.instance.delete(notebook.id);
    toast.success(message: l10n.diary.notebookDeleted);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: NotebookStore.instance,
      builder: (context, _) {
        final notebooks = NotebookStore.instance.notebooks;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.diary.notebookTitle)),
          floatingActionButton: FloatingActionButton(
            heroTag: 'notebookManagerFab',
            tooltip: l10n.diary.notebookNew,
            onPressed: _onAdd,
            child: const Icon(LucideIcons.plus),
          ),
          body: notebooks.isEmpty
              ? _Empty(onAdd: _onAdd)
              : ListView.builder(
                  padding: const .fromLTRB(12, 8, 12, 88),
                  itemCount: notebooks.length,
                  itemBuilder: (context, index) {
                    final notebook = notebooks[index];
                    return _NotebookTile(
                      notebook: notebook,
                      onOpen: () =>
                          NotebookDetailRoute(
                            notebookId: notebook.id,
                          ).push(context),
                      onEdit: () => _onEdit(notebook),
                      onDelete: () => _onDelete(notebook),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  final VoidCallback onAdd;

  const _Empty({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final typo = context.theme.typography;
    return Center(
      child: Column(
        mainAxisSize: .min,
        children: [
          Icon(LucideIcons.bookText, size: 48, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            context.l10n.diary.notebookEmpty,
            style: typo.titleMedium.onSurface,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(LucideIcons.plus),
            label: Text(context.l10n.diary.notebookNew),
          ),
        ],
      ),
    );
  }
}

class _NotebookTile extends StatelessWidget {
  final Notebook notebook;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _NotebookTile({
    required this.notebook,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final typo = context.theme.typography;
    final color = categoryColorOf(colorValue: notebook.color, id: notebook.id);
    final onColor = onCategoryColor(color);
    final desc = notebook.description.trim();
    return Card.filled(
      margin: const .symmetric(vertical: 4),
      color: colors.surfaceContainerLow,
      clipBehavior: .antiAlias,
      child: ListTile(
        onTap: onOpen,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: color, borderRadius: .circular(13)),
          child: Icon(LucideIcons.bookText, size: 21, color: onColor),
        ),
        title: Text(
          notebook.name,
          maxLines: 1,
          overflow: .ellipsis,
          style: typo.titleMedium.onSurface,
        ),
        subtitle: desc.isEmpty
            ? null
            : Text(
                desc,
                maxLines: 2,
                overflow: .ellipsis,
                style: typo.bodySmall.onSurfaceVariant,
              ),
        trailing: MMenuButton<String>(
          tooltip: context.l10n.common.more,
          onSelected: (key) {
            switch (key) {
              case 'edit':
                onEdit();
              case 'delete':
                onDelete();
            }
          },
          entries: [
            MMenuEntry(
              value: 'edit',
              label: context.l10n.diary.rename,
              icon: LucideIcons.squarePen,
            ),
            MMenuEntry(
              value: 'delete',
              label: context.l10n.common.delete,
              icon: LucideIcons.trash2,
              isDestructive: true,
            ),
          ],
          child: Padding(
            padding: const .all(12),
            child: Icon(
              LucideIcons.ellipsisVertical,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class NotebookDraft {
  final String name;
  final int? color;
  final String description;

  const NotebookDraft({
    required this.name,
    required this.color,
    required this.description,
  });
}

Future<NotebookDraft?> showNotebookEditor(
  BuildContext context, {
  required String initialName,
  required int? initialColor,
  required String initialDescription,
}) async {
  final draft = _NotebookDraft(
    name: initialName,
    color: initialColor,
    description: initialDescription,
  );
  final contentKey = GlobalKey<_NotebookEditorContentState>();
  final confirmed = await MAlert.show<bool>(
    context,
    content: _NotebookEditorContent(key: contentKey, draft: draft),
    actions: [
      MAction(label: context.l10n.common.cancel, value: false),
      MAction(
        label: context.l10n.common.ok,
        value: true,
        isPrimary: true,
        onIntercept: () => contentKey.currentState?.validate() ?? false,
      ),
    ],
  );
  if (confirmed != true) return null;
  return NotebookDraft(
    name: draft.name.trim(),
    color: draft.color,
    description: draft.description.trim(),
  );
}

class _NotebookDraft {
  String name;
  int? color;
  String description;

  _NotebookDraft({
    required this.name,
    required this.color,
    required this.description,
  });
}

class _NotebookEditorContent extends StatefulWidget {
  final _NotebookDraft draft;

  const _NotebookEditorContent({super.key, required this.draft});

  @override
  State<_NotebookEditorContent> createState() => _NotebookEditorContentState();
}

class _NotebookEditorContentState extends State<_NotebookEditorContent> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.draft.name,
  );

  late final TextEditingController _descController = TextEditingController(
    text: widget.draft.description,
  );

  bool _edited = false;

  bool validate() {
    final ok = widget.draft.name.trim().isNotEmpty;
    if (!ok && !_edited) setState(() => _edited = true);
    return ok;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final l10n = context.l10n;
    OutlineInputBorder border([BorderSide side = .none]) => OutlineInputBorder(
      borderRadius: AppBorderRadius.mediumBorderRadius,
      borderSide: side,
    );

    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      children: [
        TextField(
          controller: _nameController,
          autofocus: true,
          textInputAction: .next,
          onChanged: (value) => setState(() {
            _edited = true;
            widget.draft.name = value;
          }),
          style: context.theme.typography.bodyLarge.onSurface,
          decoration: InputDecoration(
            hintText: l10n.diary.notebookNameHint,
            errorText: _edited && widget.draft.name.trim().isEmpty
                ? l10n.diary.notebookNameEmpty
                : null,
            filled: true,
            isDense: true,
            fillColor: colors.surfaceContainerHighest,
            contentPadding: const .symmetric(horizontal: 16, vertical: 13),
            border: border(),
            enabledBorder: border(),
            focusedBorder: border(
              BorderSide(color: colors.primary, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descController,
          textInputAction: .done,
          onChanged: (value) => widget.draft.description = value,
          style: context.theme.typography.bodyLarge.onSurface,
          decoration: InputDecoration(
            hintText: l10n.diary.notebookDescHint,
            filled: true,
            isDense: true,
            fillColor: colors.surfaceContainerHighest,
            contentPadding: const .symmetric(horizontal: 16, vertical: 13),
            border: border(),
            enabledBorder: border(),
            focusedBorder: border(
              BorderSide(color: colors.primary, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.diary.notebookColorLabel,
          style: context.theme.typography.labelMedium.onSurfaceVariant,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in kCategoryPalette)
              GestureDetector(
                key: ValueKey('notebook-swatch-${c.toARGB32()}'),
                onTap: () => setState(() => widget.draft.color = c.toARGB32()),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: c,
                    shape: .circle,
                    border: .all(
                      color: widget.draft.color == c.toARGB32()
                          ? colors.onSurface
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
