import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:moodiary_platform/moodiary_platform.dart';

class AppVersion implements Comparable<AppVersion> {
  final List<int> parts;
  final int build;
  final String raw;

  const AppVersion({
    required this.parts,
    required this.build,
    required this.raw,
  });

  String get display => raw;

  @override
  int compareTo(AppVersion other) {
    final length = parts.length > other.parts.length
        ? parts.length
        : other.parts.length;
    for (var i = 0; i < length; i++) {
      final a = i < parts.length ? parts[i] : 0;
      final b = i < other.parts.length ? other.parts[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    return build.compareTo(other.build);
  }

  static AppVersion? parse(String text) {
    final match = RegExp(
      r'(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?',
    ).firstMatch(text);
    if (match == null) return null;
    final parts = [
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ];
    final build = int.tryParse(match.group(4) ?? '') ?? 0;
    final name = parts.join('.');
    final raw = build > 0 ? '$name+$build' : name;
    return AppVersion(parts: parts, build: build, raw: raw);
  }

  static String format({required List<int> parts, required int build}) {
    final name = parts.join('.');
    return '$name+$build';
  }
}

class UpdateInfo {
  final AppVersion version;
  final String title;
  final String notes;
  final String assetName;
  final String downloadUrl;
  final int size;

  const UpdateInfo({
    required this.version,
    required this.title,
    required this.notes,
    required this.assetName,
    required this.downloadUrl,
    required this.size,
  });
}

class UpdateService {
  static const String repo = 'TeYoMe/moodiary';
  static const MethodChannel _channel = MethodChannel(
    'cn.yooss.moodiary/app_update',
  );

  static Future<AppVersion> currentVersion() async {
    final info = await AppInfo.getPackageInfo();
    final version = AppVersion.parse(
      '${info.version}+${info.buildNumber}',
    );
    if (version != null) return version;
    return AppVersion(
      parts: const [0, 0, 0],
      build: int.tryParse(info.buildNumber) ?? 0,
      raw: '${info.version}+${info.buildNumber}',
    );
  }

  static Future<UpdateInfo?> fetchLatest() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(
        Uri.parse(
          'https://api.github.com/repos/$repo/releases?per_page=30',
        ),
      );
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'Moodiary-Updater');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw HttpException('GitHub API ${response.statusCode}');
      }
      final data = jsonDecode(body);
      if (data is! List) return null;
      UpdateInfo? best;
      for (final item in data) {
        if (item is! Map<String, dynamic>) continue;
        if (item['draft'] == true) continue;
        final assets = item['assets'];
        if (assets is! List) continue;
        Map<String, dynamic>? apk;
        for (final raw in assets) {
          if (raw is! Map<String, dynamic>) continue;
          final name = (raw['name'] ?? '').toString();
          if (!name.toLowerCase().endsWith('.apk')) continue;
          if (apk == null || name.toLowerCase().contains('arm64')) {
            apk = raw;
          }
        }
        if (apk == null) continue;
        final name = (apk['name'] ?? '').toString();
        final tag = (item['tag_name'] ?? '').toString();
        var version = AppVersion.parse(name);
        if (version == null || version.build == 0) {
          final fromTag = AppVersion.parse(tag);
          if (fromTag != null) {
            version = AppVersion(
              parts: fromTag.parts,
              build: version?.build ?? fromTag.build,
              raw: AppVersion.format(
                parts: fromTag.parts,
                build: version?.build ?? fromTag.build,
              ),
            );
          }
        }
        if (version == null) continue;
        final url = (apk['browser_download_url'] ?? '').toString();
        if (url.isEmpty) continue;
        final info = UpdateInfo(
          version: version,
          title: (item['name'] ?? tag).toString(),
          notes: (item['body'] ?? '').toString(),
          assetName: name,
          downloadUrl: url,
          size: (apk['size'] as num?)?.toInt() ?? 0,
        );
        if (best == null || info.version.compareTo(best.version) > 0) {
          best = info;
        }
      }
      return best;
    } finally {
      client.close(force: true);
    }
  }

  static Future<File> download(
    UpdateInfo info, {
    void Function(int received, int total)? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('仅支持 Android 在线更新');
    }
    final cachePath = await _channel.invokeMethod<String>('getCacheDir');
    if (cachePath == null || cachePath.isEmpty) {
      throw StateError('无法获取缓存目录');
    }
    final dir = Directory('$cachePath/updates');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final target = File('${dir.path}/moodiary-update.apk');
    if (target.existsSync() &&
        info.size > 0 &&
        target.lengthSync() == info.size) {
      onProgress?.call(info.size, info.size);
      return target;
    }
    final partial = File('${target.path}.part');
    if (partial.existsSync()) partial.deleteSync();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    IOSink? sink;
    try {
      final request = await client.getUrl(Uri.parse(info.downloadUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'Moodiary-Updater');
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final total = response.contentLength > 0
          ? response.contentLength
          : info.size;
      final output = partial.openWrite();
      sink = output;
      var received = 0;
      var lastPercent = -1;
      await for (final chunk in response) {
        output.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          final percent = (received * 100 / total).floor();
          if (percent != lastPercent) {
            lastPercent = percent;
            onProgress(received, total);
          }
        }
      }
      await output.flush();
      await output.close();
      sink = null;
      if (info.size > 0 && partial.lengthSync() != info.size) {
        throw const FormatException('安装包大小不匹配');
      }
      if (target.existsSync()) target.deleteSync();
      partial.renameSync(target.path);
      return target;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      if (partial.existsSync()) {
        try {
          partial.deleteSync();
        } catch (_) {}
      }
      client.close(force: true);
    }
  }

  static Future<bool> canInstall() async {
    if (!Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('canInstall') ?? false;
  }

  static Future<String> install(String apkPath) async {
    final result = await _channel.invokeMethod<String>('installApk', {
      'path': apkPath,
    });
    return result ?? 'started';
  }
}
