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

  String get key => '${parts.join('.')}+$build';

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
      r'(\d+)\.(\d+)\.(\d+)(?:[ +._-](\d+))?',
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
}

class UpdateInfo {
  final AppVersion version;
  final String title;
  final String notes;
  final String assetName;
  final List<String> downloadUrls;
  final int size;

  const UpdateInfo({
    required this.version,
    required this.title,
    required this.notes,
    required this.assetName,
    required this.downloadUrls,
    required this.size,
  });
}

class _Candidate {
  final AppVersion version;
  final String title;
  final String notes;
  final String assetName;
  final String url;
  final int size;

  const _Candidate({
    required this.version,
    required this.title,
    required this.notes,
    required this.assetName,
    required this.url,
    required this.size,
  });
}

class UpdateService {
  static const String githubRepo = 'TeYoMe/moodiary';
  static const String giteeRepo = 'luxianhu_admin/moodiary';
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
      final candidates = <_Candidate>[];
      Object? lastError;
      try {
        candidates.addAll(await _fetchGithub(client));
      } catch (error) {
        lastError = error;
      }
      try {
        candidates.addAll(await _fetchGitee(client));
      } catch (error) {
        lastError ??= error;
      }
      if (candidates.isEmpty) {
        if (lastError != null) throw lastError;
        return null;
      }
      final merged = <String, UpdateInfo>{};
      for (final candidate in candidates) {
        final key = candidate.version.key;
        final existing = merged[key];
        if (existing == null) {
          merged[key] = UpdateInfo(
            version: candidate.version,
            title: candidate.title,
            notes: candidate.notes,
            assetName: candidate.assetName,
            downloadUrls: [candidate.url],
            size: candidate.size,
          );
        } else {
          final urls = [...existing.downloadUrls];
          if (!urls.contains(candidate.url)) urls.add(candidate.url);
          urls.sort((a, b) {
            final aGitee = a.contains('gitee.com');
            final bGitee = b.contains('gitee.com');
            if (aGitee == bGitee) return 0;
            return aGitee ? -1 : 1;
          });
          merged[key] = UpdateInfo(
            version: existing.version,
            title: existing.title.isNotEmpty
                ? existing.title
                : candidate.title,
            notes: existing.notes.isNotEmpty ? existing.notes : candidate.notes,
            assetName: existing.assetName.isNotEmpty
                ? existing.assetName
                : candidate.assetName,
            downloadUrls: urls,
            size: existing.size > 0 ? existing.size : candidate.size,
          );
        }
      }
      UpdateInfo? best;
      for (final info in merged.values) {
        if (best == null || info.version.compareTo(best.version) > 0) {
          best = info;
        }
      }
      return best;
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<_Candidate>> _fetchGithub(HttpClient client) async {
    final request = await client.getUrl(
      Uri.parse(
        'https://api.github.com/repos/$githubRepo/releases?per_page=30',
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
    return _parseReleases(jsonDecode(body));
  }

  static Future<List<_Candidate>> _fetchGitee(HttpClient client) async {
    final request = await client.getUrl(
      Uri.parse(
        'https://gitee.com/api/v5/repos/$giteeRepo/releases?per_page=30',
      ),
    );
    request.headers.set(HttpHeaders.userAgentHeader, 'Moodiary-Updater');
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw HttpException('Gitee API ${response.statusCode}');
    }
    return _parseReleases(jsonDecode(body));
  }

  static List<_Candidate> _parseReleases(dynamic data) {
    if (data is! List) return const [];
    final result = <_Candidate>[];
    for (final item in data) {
      if (item is! Map) continue;
      if (item['draft'] == true || item['prerelease'] == true) continue;
      final assets = item['assets'];
      if (assets is! List) continue;
      Map? apk;
      for (final raw in assets) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString();
        if (!name.toLowerCase().endsWith('.apk')) continue;
        final url = (raw['browser_download_url'] ?? '').toString();
        if (url.isEmpty) continue;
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
          final build = version?.build ?? fromTag.build;
          version = AppVersion(
            parts: fromTag.parts,
            build: build,
            raw: build > 0
                ? '${fromTag.parts.join('.')}+$build'
                : fromTag.parts.join('.'),
          );
        }
      }
      if (version == null) continue;
      final url = (apk['browser_download_url'] ?? '').toString();
      if (url.isEmpty) continue;
      result.add(
        _Candidate(
          version: version,
          title: (item['name'] ?? tag).toString(),
          notes: (item['body'] ?? '').toString(),
          assetName: name,
          url: url,
          size: (apk['size'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return result;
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
    Object? lastError;
    for (final url in info.downloadUrls) {
      if (partial.existsSync()) partial.deleteSync();
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 30);
      IOSink? sink;
      try {
        onProgress?.call(0, info.size);
        final request = await client.getUrl(Uri.parse(url));
        request.headers.set(HttpHeaders.userAgentHeader, 'Moodiary-Updater');
        request.followRedirects = true;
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
      } catch (error) {
        lastError = error;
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
    throw lastError ?? const HttpException('下载失败');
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
