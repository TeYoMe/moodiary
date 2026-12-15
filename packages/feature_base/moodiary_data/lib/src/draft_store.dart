import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moodiary_di/moodiary_di.dart';
import 'package:moodiary_models/moodiary_models.dart';
import 'package:moodiary_storage/moodiary_storage.dart';

/// 草稿箱：新建日记在点「保存」前只写入这里，不会进入正式日记、日历和统计。
class DraftStore extends ChangeNotifier {
  DraftStore._();

  static final DraftStore instance = DraftStore._();

  Map<String, Diary>? _cache;

  Map<String, Diary> _load() {
    final cached = _cache;
    if (cached != null) return cached;
    final decoded = _decode();
    _cache = decoded;
    return decoded;
  }

  Map<String, Diary> _decode() {
    final raw = MoodiaryKVs.drafts.get();
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, Diary>{};
      decoded.forEach((key, value) {
        if (key is! String || value is! Map) return;
        try {
          final diary = Diary.fromJson(Map<String, dynamic>.from(value));
          result[diary.id] = diary;
        } catch (_) {
          // 跳过损坏的单条草稿，不影响其它草稿
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  List<Diary> get drafts {
    final list = _load().values.toList();
    list.sort((a, b) => b.lastModified.compareTo(a.lastModified));
    return list;
  }

  int get length => _load().length;

  Diary? byId(String id) => _load()[id];

  bool contains(String id) => _load().containsKey(id);

  void save(Diary diary) {
    final map = Map<String, Diary>.from(_load());
    map[diary.id] = diary;
    _persist(map);
  }

  void remove(String id) {
    final current = _load();
    if (!current.containsKey(id)) return;
    final map = Map<String, Diary>.from(current)..remove(id);
    _persist(map);
  }

  void _persist(Map<String, Diary> map) {
    _cache = map;
    MoodiaryKVs.drafts.set(
      jsonEncode({
        for (final entry in map.entries) entry.key: entry.value.toJson(),
      }),
    );
    notifyListeners();
  }
}
