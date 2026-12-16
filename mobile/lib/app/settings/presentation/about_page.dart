import 'dart:io';

import 'package:moodiary_components/moodiary_components.dart';
import 'package:moodiary_i18n/moodiary_i18n.dart';
import 'package:moodiary_platform/moodiary_platform.dart';
import 'package:url_launcher/url_launcher.dart';

import 'update_service.dart';

const _legalese =
    'Moodiary is free software licensed under the GNU General Public License '
    'v3.0. The licenses below cover the Dart, Rust and JavaScript packages it '
    'is built on.';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> with WidgetsBindingObserver {
  PackageInfo? _packageInfo;
  String _systemVersion = '...';
  bool _checkingUpdate = false;
  String? _pendingInstallPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final path = _pendingInstallPath;
    if (path == null) return;
    Future<void>.delayed(const Duration(milliseconds: 400), () async {
      if (!mounted || _pendingInstallPath == null) return;
      try {
        if (await UpdateService.canInstall()) {
          await _launchInstaller(path);
        }
      } catch (_) {
        // 权限检查失败时忽略，用户仍可再次点击检查更新重试
      }
    });
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    const prefix = 'Exception: ';
    return text.startsWith(prefix) ? text.substring(prefix.length) : text;
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final l10n = context.l10n;
    try {
      final current = await UpdateService.currentVersion();
      final latest = await UpdateService.fetchLatest();
      if (!mounted) return;
      if (latest == null) {
        toast.info(message: l10n.app.updateNoAsset);
        return;
      }
      if (latest.version.compareTo(current) <= 0) {
        toast.info(message: l10n.app.aboutUpToDate);
        return;
      }
      final notes = latest.notes.trim();
      final confirmed = await MAlert.confirm(
        context,
        title: l10n.app.updateFoundTitle(version: latest.version.display),
        message:
            l10n.app.updateFoundMessage(
              current: current.display,
              latest: latest.version.display,
            ) +
            (notes.isEmpty ? '' : '\n\n$notes'),
        confirmLabel: l10n.app.updateInstallNow,
        cancelLabel: l10n.common.cancel,
      );
      if (confirmed != true || !mounted) return;
      await _downloadAndInstall(latest);
    } catch (error) {
      if (mounted) {
        toast.error(
          message: l10n.app.updateCheckFailed(error: _friendlyError(error)),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _downloadAndInstall(UpdateInfo info) async {
    final l10n = context.l10n;
    final progress = ValueNotifier<String>(l10n.app.updatePreparing);
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(l10n.app.updateDownloadingTitle),
          content: Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: progress,
                  builder: (_, value, _) => Text(value),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    void closeDialog() {
      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      final file = await UpdateService.download(
        info,
        onProgress: (received, total) {
          final percent = total > 0
              ? (received * 100 / total).clamp(0, 100).round()
              : 0;
          progress.value = l10n.app.updateDownloading(percent: percent);
        },
      );
      closeDialog();
      _pendingInstallPath = file.path;
      await _launchInstaller(file.path);
    } catch (error) {
      closeDialog();
      if (mounted) {
        toast.error(
          message: l10n.app.updateDownloadFailed(error: _friendlyError(error)),
        );
      }
    }
  }

  Future<void> _launchInstaller(String path) async {
    final l10n = context.l10n;
    try {
      final result = await UpdateService.install(path);
      if (!mounted) return;
      if (result == 'need_permission') {
        _pendingInstallPath = path;
        await MAlert.notice(
          context,
          title: l10n.app.aboutCheckUpdate,
          message: l10n.app.updateNeedPermission,
        );
      } else {
        _pendingInstallPath = null;
      }
    } catch (error) {
      _pendingInstallPath = null;
      if (mounted) {
        toast.error(
          message: l10n.app.updateInstallFailed(error: _friendlyError(error)),
        );
      }
    }
  }

  Future<void> _load() async {
    final pkg = await AppInfo.getPackageInfo();
    final device = await AppInfo.getInfo();
    if (!mounted) return;
    setState(() {
      _packageInfo = pkg;
      _systemVersion = _formatSystemVersion(device);
    });
  }

  String _formatSystemVersion(BaseDeviceInfo info) {
    if (info is AndroidDeviceInfo) return 'Android ${info.version.release}';
    if (info is IosDeviceInfo) return 'iOS ${info.systemVersion}';
    if (info is MacOsDeviceInfo) return 'macOS ${info.osRelease}';
    if (info is WindowsDeviceInfo) {
      return 'Windows ${info.displayVersion}';
    }
    if (info is LinuxDeviceInfo) {
      return info.prettyName;
    }
    return Platform.operatingSystem;
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: .externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colors;
    final appVersion = _packageInfo == null
        ? '...'
        : '${_packageInfo!.version}+${_packageInfo!.buildNumber}';
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.app.about)),
      body: SingleChildScrollView(
        padding: const .all(16),
        child: Column(
          spacing: 32,
          children: [
            _LogoTitle(appVersion: appVersion, systemVersion: _systemVersion),
            Card.filled(
              color: scheme.surfaceContainerLow,
              margin: .zero,
              child: Column(
                children: [
                  SettingListTile(
                    isFirst: true,
                    leading: Icon(
                      LucideIcons.refreshCw,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: context.l10n.app.aboutCheckUpdate,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      color: scheme.onSurfaceVariant,
                    ),
                    onTap: _checkingUpdate ? null : _checkUpdate,
                  ),
                  SettingListTile(
                    leading: Icon(
                      LucideIcons.code,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: context.l10n.app.aboutSource,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      color: scheme.onSurfaceVariant,
                    ),
                    onTap: () => _open('https://github.com/TeYoMe/moodiary'),
                  ),
                  SettingListTile(
                    leading: Icon(
                      LucideIcons.scale,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: context.l10n.app.aboutLicenses,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      color: scheme.onSurfaceVariant,
                    ),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'Moodiary',
                      applicationVersion: appVersion,
                      applicationLegalese: _legalese,
                    ),
                  ),
                  SettingListTile(
                    isLast: true,
                    leading: Icon(
                      LucideIcons.bug,
                      color: scheme.onSurfaceVariant,
                    ),
                    title: context.l10n.app.aboutFeedback,
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      color: scheme.onSurfaceVariant,
                    ),
                    onTap: () => _open('https://answer.moodiary.net'),
                  ),
                ],
              ),
            ),
            const _IcpFiling(),
          ],
        ),
      ),
    );
  }
}

class _LogoTitle extends StatelessWidget {
  final String appVersion;
  final String systemVersion;

  const _LogoTitle({required this.appVersion, required this.systemVersion});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      mainAxisSize: .min,
      spacing: 16,
      children: [
        const MoodiaryLogo(size: 160),
        Row(
          mainAxisAlignment: .center,
          children: [
            Text(appVersion, style: theme.typography.labelSmall.primary),
            const SizedBox(height: 10, child: VerticalDivider(thickness: 2)),
            Text(systemVersion, style: theme.typography.labelSmall.onSurface),
          ],
        ),
      ],
    );
  }
}

class _IcpFiling extends StatelessWidget {
  const _IcpFiling();

  @override
  Widget build(BuildContext context) {
    return Text(
      '赣ICP备2022010939号-4A',
      style: context.theme.typography.labelMedium.onSurfaceVariant,
    );
  }
}
