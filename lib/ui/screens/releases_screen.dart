import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../core/app_version.dart';
import '../../core/utils/dr_date.dart';
import '../../services/release_service.dart';
import '../../services/update_service.dart';
import '../widgets/common.dart';

/// «Релизы GitHub»: cached list of public GitHub Releases, assets, notes and
/// the auto-update controls (local folder + mirror + GitHub Releases).
class ReleasesScreen extends StatefulWidget {
  const ReleasesScreen({super.key});

  @override
  State<ReleasesScreen> createState() => _ReleasesScreenState();
}

class _ReleasesScreenState extends State<ReleasesScreen> {
  int _visibleCount = 8;

  Future<void> _checkUpdates() async {
    final controller = AppScope.read(context);
    final res = await controller.checkForUpdates();
    if (!mounted) return;
    final isError =
        res.status != UpdateCheckStatus.updateAvailable &&
        res.status != UpdateCheckStatus.upToDate &&
        res.status != UpdateCheckStatus.noManifest;
    showSnack(context, res.message, error: isError);
  }

  Future<void> _refreshReleases() async {
    final controller = AppScope.read(context);
    final err = await controller.refreshReleases();
    if (!mounted) return;
    if (err != null) {
      showSnack(context, err, error: true);
    } else {
      showSnack(
        context,
        'Список релизов обновлён: ${controller.githubReleases.length}.',
      );
    }
  }

  Future<void> _installUpdate() async {
    final controller = AppScope.read(context);
    final cand = controller.availableUpdate;
    if (cand == null) return;
    final manifestNote = cand.hasManifest
        ? ''
        : ' (без docradar_update.json — структура и SHA-256 проверены)';
    final ok = await confirmAction(
      context,
      title: 'Установить обновление ${cand.version}?',
      message:
          'Проверенный пакет ${cand.spec.fileName} (${cand.sourceLabel})$manifestNote будет установлен поверх текущей версии с полным сохранением данных. DocRadar закроет хранилище и перезапустится (Windows) либо откроет системный установщик APK (Android).',
      confirmLabel: 'Установить',
    );
    if (!ok || !mounted) return;
    final res = await controller.installAvailableUpdate();
    if (mounted) showSnack(context, res.message, error: !res.ok);
  }

  Future<void> _installFromFile() async {
    final controller = AppScope.read(context);
    final isAndroid = !kIsWeb && Platform.isAndroid;
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: isAndroid ? const ['apk'] : const ['zip'],
        dialogTitle: isAndroid
            ? 'Выберите APK обновления DocRadar'
            : 'Выберите ZIP-архив обновления DocRadar',
      );
      if (picked.isEmpty || !mounted) return;
      final pf = picked.first;
      File file;
      File? tempCopy;
      if (pf.path != null && File(pf.path!).existsSync()) {
        file = File(pf.path!);
      } else {
        final bytes = await pf.readAsBytes();
        final tmp = File(
          p.join(
            controller.updatePickedFolder.path,
            pf.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_'),
          ),
        );
        tmp.parent.createSync(recursive: true);
        await tmp.writeAsBytes(bytes, flush: true);
        file = tmp;
        tempCopy = tmp;
      }
      final res = await controller.prepareLocalUpdateFile(file);
      if (tempCopy != null && tempCopy.existsSync()) {
        try {
          tempCopy.deleteSync();
        } catch (_) {}
      }
      if (!mounted) return;
      if (!res.hasUpdate) {
        showSnack(context, res.message, error: true);
        return;
      }
      await _installUpdate();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось выбрать файл обновления: $e', error: true);
      }
    }
  }

  Future<void> _openUrl(String url) async {
    final controller = AppScope.read(context);
    final ok = await controller.openExternalUrl(url);
    if (!mounted) return;
    if (!ok) {
      showSnack(
        context,
        'Не удалось открыть ссылку в браузере. Скопируйте адрес: $url',
        error: true,
      );
    }
  }

  Future<void> _downloadAsset(ReleaseInfo release, ReleaseAsset asset) async {
    final controller = AppScope.read(context);
    final res = await controller.downloadReleaseAsset(release, asset);
    if (!mounted) return;
    showSnack(context, res.message, error: !res.ok);
  }

  Future<void> _showNotes(ReleaseInfo release) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(release.displayName),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 460),
          child: SingleChildScrollView(
            child: SelectableText(
              release.body.trim().isEmpty
                  ? 'Описание релиза не заполнено.'
                  : release.body.trim(),
              style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final releases = controller.githubReleases;
    final visible = releases.take(_visibleCount).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Релизы GitHub',
                      subtitle:
                          'Текущая версия: $appVersionName (сборка $appVersionCode) · репозиторий ${controller.releaseService.repo}',
                      actions: [
                        FilledButton.icon(
                          onPressed: controller.updateChecking
                              ? null
                              : _checkUpdates,
                          icon: controller.updateChecking
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.system_update_rounded,
                                  size: 18,
                                ),
                          label: Text(
                            controller.updateChecking
                                ? 'Проверка…'
                                : 'Проверить обновления',
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const Key('releases-install-update-file'),
                          onPressed: controller.updateChecking
                              ? null
                              : _installFromFile,
                          icon: const Icon(Icons.upload_file_rounded, size: 18),
                          label: const Text('Из файла'),
                        ),
                        OutlinedButton.icon(
                          onPressed: controller.releasesLoading
                              ? null
                              : _refreshReleases,
                          icon: controller.releasesLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Обновить релизы'),
                        ),
                      ],
                    ),
                    _buildUpdateStatus(controller, theme),
                    const SizedBox(height: 12),
                    _buildOfflineBanner(controller, theme),
                    const SizedBox(height: 12),
                    if (releases.isEmpty && !controller.releasesLoading)
                      SectionCard(
                        title: 'Релизы ещё не загружены',
                        subtitle: 'Приложение работает офлайн. Список публичных релизов GitHub загружается только по кнопке «Обновить релизы» или при проверке обновлений и сохраняется в локальный кэш.',
                        icon: Icons.cloud_download_outlined,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton.tonalIcon(
                            onPressed: controller.releasesLoading
                                ? null
                                : _refreshReleases,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Загрузить релизы'),
                          ),
                        ),
                      )
                    else ...[
                      for (final release in visible) ...[
                        _ReleaseCard(
                          release: release,
                          controller: controller,
                          onOpenUrl: _openUrl,
                          onDownload: _downloadAsset,
                          onShowNotes: _showNotes,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (releases.length > visible.length)
                        Center(
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() => _visibleCount += 8),
                            icon: const Icon(Icons.expand_more_rounded),
                            label: Text(
                              'Показать ещё (${releases.length - visible.length})',
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildUpdateStatus(AppController controller, ThemeData theme) {
    final progress = controller.updateProgress;
    final candidate = controller.availableUpdate;
    final check = controller.updateCheck;
    final manifest = controller.cachedReleaseManifest;
    final manifestNewer = controller.releaseHasUpdate;

    return SectionCard(
      title: 'Автообновление',
      subtitle:
          'Проверяются локальная папка (включая прямые .zip/.apk без манифеста), зеркало${controller.settings.autoUpdateMirrorUrl.trim().isEmpty ? ' (не задано)' : ' (${_mirrorLabel(controller.settings.autoUpdateMirrorUrl)})'} и GitHub Releases. Пакет устанавливается поверх с сохранением данных после проверки структуры и SHA-256.',
      icon: Icons.system_update_alt_rounded,
      trailing: controller.settings.autoUpdateEnabled
          ? null
          : const Chip(
              avatar: Icon(Icons.pause_circle_outline, size: 16),
              label: Text('Автопроверка выключена'),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.updateChecking || progress != null) ...[
            Text(
              progress?.message ?? 'Проверка обновлений…',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: progress?.fraction),
            const SizedBox(height: 10),
          ],
          if (candidate != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.55,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Доступно обновление ${candidate.version} (сборка ${candidate.buildNumber})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Источник: ${candidate.sourceLabel} · ${candidate.spec.fileName} · ${formatBytes(candidate.spec.sizeBytes)}',
                    style: theme.textTheme.labelSmall,
                  ),
                  if (candidate.releasedAt != null)
                    Text(
                      'Опубликовано: ${formatDateTime(candidate.releasedAt!.toLocal())}',
                      style: theme.textTheme.labelSmall,
                    ),
                  if (candidate.notes.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      candidate.notes.trim(),
                      style: theme.textTheme.bodySmall,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    'SHA-256: ${candidate.spec.sha256}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: controller.updateChecking
                            ? null
                            : _installUpdate,
                        icon: const Icon(Icons.download_done_rounded, size: 18),
                        label: Text('Установить ${candidate.version}'),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.updateChecking
                            ? null
                            : _checkUpdates,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Проверить снова'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else if (manifest != null && manifestNewer) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer.withValues(
                  alpha: 0.6,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'В кэше релизов есть манифест версии ${manifest.version} (сборка ${manifest.buildNumber}) — новее установленной. Нажмите «Проверить обновления», чтобы скачать и проверить пакет.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ] else if (check != null) ...[
            Row(
              children: [
                Icon(
                  check.hasUpdate
                      ? Icons.system_update_alt_rounded
                      : check.status == UpdateCheckStatus.upToDate
                      ? Icons.verified_rounded
                      : Icons.info_outline_rounded,
                  size: 18,
                  color: check.hasUpdate
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(check.message, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
            if (check.attempts.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final attempt in check.attempts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        attempt.ok
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                        size: 15,
                        color: attempt.ok
                            ? theme.colorScheme.primary
                            : theme.colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${attempt.label}: ${attempt.message}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: attempt.ok
                                ? theme.colorScheme.onSurfaceVariant
                                : theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (check.usedFallback)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Использовано переключение на резервный источник.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ] else
            Text(
              'Проверка ещё не выполнялась. Нажмите «Проверить обновления» — приложение проверит папку, зеркало и GitHub Releases.',
              style: theme.textTheme.bodySmall,
            ),
          if (controller.updateMessage != null &&
              candidate == null &&
              check == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                controller.updateMessage!,
                style: theme.textTheme.labelSmall,
              ),
            ),
          if (controller.lastUpdateCheckAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Последняя проверка: ${formatDateTime(controller.lastUpdateCheckAt!)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _mirrorLabel(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      return uri.host;
    }
    return 'папка';
  }

  Widget _buildOfflineBanner(AppController controller, ThemeData theme) {
    final fetched = controller.releasesFetchedAt;
    if (controller.releasesError != null) {
      return Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 18,
              color: theme.colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                fetched != null
                    ? 'Нет связи с GitHub — показаны сохранённые данные от ${formatDateTime(fetched.toLocal())}. ${controller.releasesError}'
                    : controller.releasesError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (controller.releasesFromCache && fetched != null) {
      return Row(
        children: [
          Icon(
            Icons.offline_pin_rounded,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Показаны сохранённые данные кэша от ${formatDateTime(fetched.toLocal())}. Сеть используется только при обновлении списка или проверке обновлений.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }
    if (fetched != null) {
      return Text(
        'Обновлено: ${formatDateTime(fetched.toLocal())} · источник: GitHub Releases',
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({
    required this.release,
    required this.controller,
    required this.onOpenUrl,
    required this.onDownload,
    required this.onShowNotes,
  });

  final ReleaseInfo release;
  final AppController controller;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(ReleaseInfo release, ReleaseAsset asset)
  onDownload;
  final Future<void> Function(ReleaseInfo release) onShowNotes;

  (String, int?)? _tagVersion() {
    final match = RegExp(r'^auto-build-(\d+(?:\.\d+)+)-b(\d+)')
        .firstMatch(release.tagName);
    if (match == null) return null;
    return (match.group(1)!, int.tryParse(match.group(2)!));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = release.effectiveDate;
    final versionInfo = _tagVersion();
    final isLatestManifest =
        controller.releaseSnapshot?.latestManifestTag == release.tagName;
    final isInstalled =
        versionInfo != null &&
        versionInfo.$1 == appVersionName &&
        versionInfo.$2 == appVersionCode;
    final hasUpdate = isLatestManifest && controller.releaseHasUpdate;
    final notes = release.body.trim();

    return SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                release.displayName,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                avatar: const Icon(Icons.sell_outlined, size: 14),
                label: Text(
                  release.tagName,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              if (release.isAutoLatest)
                const _BadgeChip(label: 'auto-latest', icon: Icons.autorenew),
              if (release.prerelease)
                const _BadgeChip(label: 'pre-release', icon: Icons.science),
              if (isInstalled)
                const _BadgeChip(
                  label: 'Установлена',
                  icon: Icons.check_circle_outline,
                  primary: true,
                ),
              if (hasUpdate)
                const _BadgeChip(
                  label: 'Доступно обновление',
                  icon: Icons.system_update_alt,
                  primary: true,
                )
              else if (isLatestManifest)
                const _BadgeChip(
                  label: 'Актуальный манифест',
                  icon: Icons.verified,
                ),
              if (versionInfo != null)
                _BadgeChip(
                  label:
                      'v${versionInfo.$1}${versionInfo.$2 != null ? ' · b${versionInfo.$2}' : ''}',
                  icon: Icons.info_outline,
                ),
            ],
          ),
          if (date != null) ...[
            const SizedBox(height: 4),
            Text(
              'Опубликовано: ${formatDateTime(date.toLocal())}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              notes,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
            ),
            if (notes.length > 280)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => onShowNotes(release),
                  child: const Text('Показать полностью'),
                ),
              ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.attachment_rounded,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                'Файлы релиза (${release.assets.length})',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (release.assets.isEmpty)
            Text(
              'В этом релизе нет прикреплённых файлов.',
              style: theme.textTheme.labelSmall,
            )
          else
            for (final asset in release.assets)
              _AssetRow(
                release: release,
                asset: asset,
                controller: controller,
                onOpenUrl: onOpenUrl,
                onDownload: onDownload,
              ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onOpenUrl(release.htmlUrl),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Открыть релиз на GitHub'),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssetRow extends StatelessWidget {
  const _AssetRow({
    required this.release,
    required this.asset,
    required this.controller,
    required this.onOpenUrl,
    required this.onDownload,
  });

  final ReleaseInfo release;
  final ReleaseAsset asset;
  final AppController controller;
  final Future<void> Function(String url) onOpenUrl;
  final Future<void> Function(ReleaseInfo release, ReleaseAsset asset)
  onDownload;

  IconData get _icon {
    if (asset.isManifest) return Icons.description_outlined;
    if (asset.name.endsWith('.apk')) return Icons.android_rounded;
    if (asset.name.endsWith('.aab')) return Icons.inventory_2_outlined;
    if (asset.name.endsWith('.zip')) return Icons.folder_zip_outlined;
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final downloading =
        controller.releaseDownloading &&
        controller.releaseDownloadAssetName == asset.name;
    final progress = downloading ? controller.releaseDownloadProgress : null;

    final info = Row(
      children: [
        Icon(_icon, size: 17, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                asset.name,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                [
                  formatBytes(asset.sizeBytes),
                  if (asset.isManifest) 'манифест SHA-256',
                  if (asset.isUpdatePackage) 'пакет обновления',
                  if (asset.isAndroidPackage && !asset.isUpdatePackage) 'APK',
                ].join(' · '),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (downloading) ...[
                const SizedBox(height: 4),
                LinearProgressIndicator(value: progress),
              ],
            ],
          ),
        ),
      ],
    );

    final actions = Wrap(
      spacing: 4,
      runSpacing: 2,
      children: [
        TextButton.icon(
          onPressed: controller.releaseDownloading
              ? null
              : () => onOpenUrl(asset.downloadUrl),
          icon: const Icon(Icons.open_in_new_rounded, size: 15),
          label: const Text('Открыть'),
        ),
        TextButton.icon(
          onPressed: controller.releaseDownloading
              ? null
              : () => onDownload(release, asset),
          icon: downloading
              ? const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_rounded, size: 15),
          label: Text(downloading ? 'Скачивание…' : 'Скачать'),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [info, actions],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 8),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({
    required this.label,
    required this.icon,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = primary
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
