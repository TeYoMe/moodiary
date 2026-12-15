import 'package:moodiary_data/moodiary_data.dart';
import 'package:moodiary_di/moodiary_di.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_router/moodiary_router.dart';
import 'package:moodiary_utils/moodiary_utils.dart';
import 'package:mui/mui.dart';

class NotebookDetailPage extends StatefulWidget {
  final String notebookId;

  const NotebookDetailPage({super.key, required this.notebookId});

  @override
  State<NotebookDetailPage> createState() => _NotebookDetailPageState();
}

class _NotebookDetailPageState extends State<NotebookDetailPage>
    with RouteAware {
  List<Diary> _all = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) moodiaryRouteObserver.subscribe(this, route);
  }

  @override
  void didPopNext() => _load();

  @override
  void dispose() {
    moodiaryRouteObserver.unsubscribe(this);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await getIt<DiaryRepository>().getAllDiaries();
      if (!mounted) return;
      setState(() {
        _all = list;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: NotebookStore.instance,
      builder: (context, _) {
        final notebook = NotebookStore.instance.byId(widget.notebookId);
        final diaries =
            _all
                .where(
                  (d) =>
                      d.show &&
                      NotebookStore.instance.notebookIdOf(d.id) ==
                          widget.notebookId,
                )
                .toList()
              ..sort((a, b) => b.time.compareTo(a.time));
        return Scaffold(
          appBar: AppBar(
            title: Text(notebook?.name ?? l10n.diary.notebookTitle),
          ),
          body: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : diaries.isEmpty
              ? const _Empty()
              : ListView.separated(
                  padding: const .all(12),
                  itemCount: diaries.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _DiaryTile(diary: diaries[index]),
                ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: .min,
        children: [
          Icon(
            LucideIcons.bookText,
            size: 48,
            color: context.theme.colors.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            context.l10n.diary.notebookDetailEmpty,
            style: context.theme.typography.titleMedium.onSurface,
          ),
        ],
      ),
    );
  }
}

class _DiaryTile extends StatelessWidget {
  final Diary diary;

  const _DiaryTile({required this.diary});

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final typo = context.theme.typography;
    final title = diary.title.trim().isEmpty
        ? context.l10n.common.untitled
        : diary.title.trim();
    final snippet = diary.contentText.trim().replaceAll(RegExp(r'\s+'), ' ');
    final sub = [
      TimeFormat.longDate(diary.time),
      if (snippet.isNotEmpty) snippet,
    ].join(' · ');
    return Card.filled(
      margin: .zero,
      color: colors.surfaceContainerLow,
      clipBehavior: .antiAlias,
      child: ListTile(
        onTap: () => DiaryRoute(diaryId: diary.id).push(context),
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
        trailing: Icon(
          LucideIcons.chevronRight,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
