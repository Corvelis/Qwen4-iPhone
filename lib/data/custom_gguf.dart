import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'model_store.dart';

class GgufFile {
  const GgufFile(this.name, this.bookmark);

  final String name;
  final String bookmark;

  factory GgufFile.fromJson(Object? value) {
    if (value case {
      'name': final String name,
      'bookmark': final String bookmark,
    } when name.isNotEmpty && bookmark.isNotEmpty) {
      return GgufFile(name, bookmark);
    }
    throw const FormatException('Invalid GGUF file reference.');
  }

  Map<String, String> toJson() => {'name': name, 'bookmark': bookmark};
}

class CustomGguf {
  const CustomGguf(this.shards, [this.projector]);

  static const _key = 'qwen4.customGguf';
  final List<GgufFile> shards;
  final GgufFile? projector;

  ModelPaths get paths => ModelPaths.bookmarks(
    shards.map((file) => file.bookmark).toList(),
    projector?.bookmark,
  );

  static CustomGguf? load(SharedPreferences preferences) {
    final stored = preferences.getString(_key);
    if (stored == null) return null;
    try {
      final value = jsonDecode(stored);
      if (value is! Map || value['shards'] is! List) return null;
      final shards = (value['shards'] as List).map(GgufFile.fromJson).toList();
      if (shards.isEmpty) return null;
      final projector = value['projector'];
      return CustomGguf(
        shards,
        projector == null ? null : GgufFile.fromJson(projector),
      );
    } on FormatException {
      return null;
    }
  }

  static Future<void> save(CustomGguf? model) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = model == null
        ? await preferences.remove(_key)
        : await preferences.setString(
            _key,
            jsonEncode({
              'shards': model.shards.map((file) => file.toJson()).toList(),
              if (model.projector case final file?) 'projector': file.toJson(),
            }),
          );
    if (!saved) throw StateError('Could not save the GGUF file selection.');
  }
}
