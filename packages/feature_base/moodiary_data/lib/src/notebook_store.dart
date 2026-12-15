import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moodiary_di/moodiary_di.dart';
import 'package:moodiary_storage/moodiary_storage.dart';
import 'package:moodiary_utils/moodiary_utils.dart';

/// 日记本：独立于分类的一套归集方式，一篇日记最多属于一本。
class Notebook {
  final String id;
  final String name;
  final int? color;
  final String description;
  final int createdAt;

  const Notebook({
    required this.id,
    required this.name,
    this.color,
    this.description = '',
    required this.createdAt,
  });

  Notebook copyWith({String? name, int? color, String? description}) =>
      Notebook(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        description: description ?? this.description,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (color != null) 'color': color,
    'description': description,
    'createdAt': createdAt,
  };

  factory Notebook.fromJson(Map<String, dynamic> json) => Notebook(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    color: (json['color'] as num?)?.toInt(),
    description: json['description'] as String? ?? '',
    createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
  );
}

/// 日记本及「日记 → 日记本」归属关系的本地存储（KV/JSON，同步读写）。
class NotebookStore extends ChangeNotifier {
  NotebookStore._();

  static final NotebookStore instance = NotebookStore._();

  List<Notebook>? _notebooksCache;
  Map<String, String>? _linksCache;

  List<Notebook> get notebooks {
    final cached = _notebooksCache;
    if (cached != null) return List.unmodifiable(cached);
    final decoded = _decodeNotebooks();
    _notebooksCache = decoded;
    return List.unmodifiable(decoded);
  }

  int get length => notebooks.length;

  Map<String, String> _links() {
    final cached = _linksCache;
    if (cached != null) return cached;
    final decoded = _decodeLinks();
    _linksCache = decoded;
    return decoded;
  }

  Notebook? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final n in notebooks) {
      if (n.id == id) return n;
    }
    return null;
  }

  String? notebookIdOf(String diaryId) => _links()[diaryId];

  Notebook? notebookOf(String diaryId) => byId(notebookIdOf(diaryId));

  Notebook create({
    required String name,
    int? color,
    String description = '',
  }) {
    final notebook = Notebook(
      id: uuidV7(),
      name: name,
      color: color,
      description: description,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _save(notebooks: [...notebooks, notebook]);
    return notebook;
  }

  void update(Notebook notebook) {
    final next = [
      for (final n in notebooks) n.id == notebook.id ? notebook : n,
    ];
    _save(notebooks: next);
  }

  void delete(String id) {
    final next = notebooks.where((n) => n.id != id).toList();
    final links = Map<String, String>.from(_links())
      ..removeWhere((_, notebookId) => notebookId == id);
    _save(notebooks: next, links: links);
  }

  void setDiaryNotebook(String diaryId, String? notebookId) {
    final links = Map<String, String>.from(_links());
    if (notebookId == null || notebookId.isEmpty) {
      if (links.remove(diaryId) == null) return;
    } else {
      if (links[diaryId] == notebookId) return;
      links[diaryId] = notebookId;
    }
    _save(links: links);
  }

  void _save({List<Notebook>? notebooks, Map<String, String>? links}) {
    if (notebooks != null) {
      _notebooksCache = notebooks;
      MoodiaryKVs.notebooks.set(
        jsonEncode([for (final n in notebooks) n.toJson()]),
      );
    }
    if (links != null) {
      _linksCache = links;
      MoodiaryKVs.diaryNotebooks.set(jsonEncode(links));
    }
    notifyListeners();
  }

  List<Notebook> _decodeNotebooks() {
    final raw = MoodiaryKVs.notebooks.get();
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <Notebook>[];
      for (final item in decoded) {
        if (item is Map) {
          final notebook = Notebook.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (notebook.id.isNotEmpty) result.add(notebook);
        }
      }
      result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return result;
    } catch (_) {
      return const [];
    }
  }

  Map<String, String> _decodeLinks() {
    final raw = MoodiaryKVs.diaryNotebooks.get();
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, String>{};
      decoded.forEach((key, value) {
        if (key is String && value is String) result[key] = value;
      });
      return result;
    } catch (_) {
      return {};
    }
  }
}
