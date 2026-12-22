import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../constants/app_colors.dart';
import '../storage/storage_service.dart';
import '../utils/app_toast.dart';
import 'notification_service.dart';

class AppUpdateInfo {
  final bool hasUpdate;
  final String currentVersion;
  final String storeVersion;
  final String? storeUrl;
  final String? releaseNotes;

  AppUpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.storeVersion,
    this.storeUrl,
    this.releaseNotes,
  });
}

class AppUpdateService {
  static bool _hasCheckedThisSession = false;
  static bool _isChecking = false;
  static bool _isDialogShowing = false;
  static bool _hasInitializedScreen = false;
  static DateTime? _lastDismissedAt;
  static BuildContext? _latestContext;

  /// Automatically checks for updates on App Store (iOS) / Play Store (Android)
  /// without requiring any backend modification.
  static Future<void> checkForUpdate(
    BuildContext context, {
    bool forceCheck = false,
    bool fromLifecycle = false,
  }) async {
    // Ignore lifecycle resume events fired during SplashScreen (e.g. iOS permission dialogs)
    if (fromLifecycle && !_hasInitializedScreen) return;
    if (!fromLifecycle) {
      _hasInitializedScreen = true;
    }

    _latestContext = context;

    if (_isChecking || _isDialogShowing) return;
    if (_hasCheckedThisSession && !forceCheck) return;

    // If user clicked "Plus tard" less than 30 minutes ago, avoid nagging on resume
    if (_lastDismissedAt != null &&
        DateTime.now().difference(_lastDismissedAt!) < const Duration(minutes: 30)) {
      return;
    }

    _isChecking = true;
    try {
      // Wait briefly for initial route transition to complete
      if (!fromLifecycle) {
        await Future.delayed(const Duration(milliseconds: 400));
      }

      final updateInfo = await checkStoreVersion();
      if (updateInfo != null && updateInfo.hasUpdate) {
        try {
          final lastNotified = StorageService.getLastNotifiedStoreVersion();
          if (lastNotified != updateInfo.storeVersion) {
            await StorageService.saveLastNotifiedStoreVersion(
              updateInfo.storeVersion,
            );
            NotificationService.showAppUpdateNotification(
              storeVersion: updateInfo.storeVersion,
              storeUrl: updateInfo.storeUrl,
              releaseNotes: updateInfo.releaseNotes,
            );
          }
        } catch (_) {}

        BuildContext? targetContext;
        if (AppToast.navigatorKey.currentContext != null &&
            AppToast.navigatorKey.currentContext!.mounted) {
          targetContext = AppToast.navigatorKey.currentContext;
        } else if (_latestContext != null && _latestContext!.mounted) {
          targetContext = _latestContext;
        } else if (context.mounted) {
          targetContext = context;
        }

        if (targetContext != null && targetContext.mounted) {
          _hasCheckedThisSession = true;
          showUpdateDialog(targetContext, updateInfo);
        }
      } else if (updateInfo != null) {
        // Successfully verified that the app is up-to-date
        _hasCheckedThisSession = true;
      }
    } catch (_) {
      // Fail silently without interrupting user experience
    } finally {
      _isChecking = false;
    }
  }

  /// Checks the official store (App Store / Play Store) for latest published version
  static Future<AppUpdateInfo?> checkStoreVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      final packageName = packageInfo.packageName;

      if (Platform.isIOS) {
        return await _checkIosAppStoreVersion(
          currentVersion: currentVersion,
          packageName: packageName,
        );
      } else if (Platform.isAndroid) {
        return await _checkAndroidPlayStoreVersion(
          currentVersion: currentVersion,
          packageName: packageName,
        );
      }
    } catch (_) {}
    return null;
  }

  static Future<AppUpdateInfo?> _checkAndroidPlayStoreVersion({
    required String currentVersion,
    required String packageName,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final storeUrl = 'https://play.google.com/store/apps/details?id=$packageName';
    final locales = ['hl=fr&gl=tn', 'hl=en&gl=us'];
    final headers = const {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
      'Cache-Control': 'no-cache, no-store, must-revalidate',
      'Pragma': 'no-cache',
    };
    final patterns = [
      RegExp(r'\[\[\["([0-9]+\.[0-9]+(?:\.[0-9]+)?)"\]\]'),
      RegExp(r'"softwareVersion"\s*:\s*"([0-9]+\.[0-9]+(?:\.[0-9]+)?)"'),
    ];

    for (final locale in locales) {
      try {
        final url = Uri.parse('$storeUrl&$locale&_cb=$ts');
        final response = await http
            .get(url, headers: headers)
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          for (final reg in patterns) {
            final match = reg.firstMatch(response.body);
            if (match != null && match.groupCount >= 1) {
              final storeVersion = (match.group(1) ?? '').trim();
              if (storeVersion.isNotEmpty) {
                return AppUpdateInfo(
                  hasUpdate: _isVersionOlder(currentVersion, storeVersion),
                  currentVersion: currentVersion,
                  storeVersion: storeVersion,
                  storeUrl: storeUrl,
                );
              }
            }
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Queries Apple iTunes Lookup API and live App Store HTML page in parallel
  /// with cache-busting so updates are detected immediately despite CDN lag.
  static Future<AppUpdateInfo?> _checkIosAppStoreVersion({
    required String currentVersion,
    required String packageName,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    const String officialTrackId = '6760540666';
    const String defaultAppStoreUrl =
        'https://apps.apple.com/tn/app/apothicare/id$officialTrackId';

    String bestStoreVersion = '';
    String bestStoreUrl = '';
    String bestReleaseNotes = '';
    String trackId = officialTrackId;

    const noCacheHeaders = {
      'Cache-Control': 'no-cache, no-store, must-revalidate',
      'Pragma': 'no-cache',
      'Expires': '0',
      'User-Agent':
          'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
    };

    void absorbCandidate({
      required String version,
      String? url,
      String? notes,
      String? foundTrackId,
    }) {
      final v = version.trim();
      if (v.isEmpty) return;
      if (foundTrackId != null && foundTrackId.trim().isNotEmpty) {
        trackId = foundTrackId.trim();
      }
      if (bestStoreVersion.isEmpty || _isVersionOlder(bestStoreVersion, v)) {
        bestStoreVersion = v;
        if (url != null && url.trim().isNotEmpty) bestStoreUrl = url.trim();
        if (notes != null && notes.trim().isNotEmpty) {
          bestReleaseNotes = notes.trim();
        }
      } else {
        if (bestStoreUrl.isEmpty && url != null && url.trim().isNotEmpty) {
          bestStoreUrl = url.trim();
        }
        if (bestReleaseNotes.isEmpty && notes != null && notes.trim().isNotEmpty) {
          bestReleaseNotes = notes.trim();
        }
      }
    }

    Future<void> queryLookup(String queryParam) async {
      try {
        final url = Uri.parse(
          'https://itunes.apple.com/lookup?$queryParam&_cb=$ts',
        );
        final response = await http
            .get(url, headers: noCacheHeaders)
            .timeout(const Duration(seconds: 6));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data is Map && (data['resultCount'] ?? 0) > 0) {
            final results = data['results'] as List?;
            if (results != null && results.isNotEmpty) {
              final result = results.first as Map;
              absorbCandidate(
                version: (result['version'] ?? '').toString(),
                url: (result['trackViewUrl'] ?? '').toString(),
                notes: (result['releaseNotes'] ?? '').toString(),
                foundTrackId: (result['trackId'] ?? '').toString(),
              );
            }
          }
        }
      } catch (_) {}
    }

    Future<void> queryAppStoreHtml() async {
      try {
        final pageUrl = '$defaultAppStoreUrl?_cb=$ts';
        final resp = await http
            .get(Uri.parse(pageUrl), headers: noCacheHeaders)
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final patterns = [
            // Svelte App Store markup (2025/2026+)
            RegExp(
              r'"primarySubtitle"\s*:\s*"Version\s+([0-9]+\.[0-9]+(?:\.[0-9]+)?)"',
              caseSensitive: false,
            ),
            RegExp(
              r'>\s*Version\s+([0-9]+\.[0-9]+(?:\.[0-9]+)?)\s*</',
              caseSensitive: false,
            ),
            // Legacy App Store markup fallbacks
            RegExp(
              r'whats-new__latest__version[^>]*>\s*(?:Version\s*)?([0-9]+\.[0-9]+(?:\.[0-9]+)?)',
              caseSensitive: false,
            ),
            RegExp(r'"versionDisplay"\s*:\s*"([0-9]+\.[0-9]+(?:\.[0-9]+)?)"'),
            RegExp(r'"softwareVersion"\s*:\s*"([0-9]+\.[0-9]+(?:\.[0-9]+)?)"'),
          ];
          for (final reg in patterns) {
            final m = reg.firstMatch(resp.body);
            if (m != null && m.groupCount >= 1) {
              final htmlVersion = (m.group(1) ?? '').trim();
              if (htmlVersion.isNotEmpty) {
                absorbCandidate(version: htmlVersion);
                break;
              }
            }
          }
        }
      } catch (_) {}
    }

    // 1. Primary parallel queries across iTunes Lookup storefronts + live App Store HTML
    await Future.wait([
      queryLookup('id=$officialTrackId&country=tn'),
      queryLookup('id=$officialTrackId&country=fr'),
      queryLookup('id=$officialTrackId&country=us'),
      queryAppStoreHtml(),
    ]);

    // 2. Fallback lookup by bundleId only if primary sources yielded nothing
    if (bestStoreVersion.isEmpty) {
      final fallbackQueries = <String>{
        if (packageName.isNotEmpty) 'bundleId=$packageName&country=tn',
        'bundleId=com.cnopt.apothicare&country=tn',
      };
      await Future.wait(fallbackQueries.map(queryLookup));
    }

    if (bestStoreVersion.isNotEmpty) {
      final resolvedUrl = bestStoreUrl.isNotEmpty
          ? bestStoreUrl
          : (trackId.isNotEmpty
              ? 'https://apps.apple.com/tn/app/apothicare/id$trackId'
              : defaultAppStoreUrl);

      return AppUpdateInfo(
        hasUpdate: _isVersionOlder(currentVersion, bestStoreVersion),
        currentVersion: currentVersion,
        storeVersion: bestStoreVersion,
        storeUrl: resolvedUrl,
        releaseNotes: bestReleaseNotes,
      );
    }

    return null;
  }

  /// Displays the update modal popup
  static void showUpdateDialog(BuildContext context, AppUpdateInfo info) {
    if (_isDialogShowing) return;
    _isDialogShowing = true;

    showDialog(
      context: context,
      barrierDismissible: true,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top Icon Badge with Glow
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF86EFAC), Color(0xFF71A246)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primaryGreen.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(
                  LucideIcons.sparkles,
                  color: Colors.white,
                  size: 32,
                ),
              ).animate().scale(duration: 400.ms, curve: Curves.easeOutBack),
              const SizedBox(height: 18),

              // Title
              const Text(
                'Mise à jour disponible !',
                style: TextStyle(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF163820),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),

              // Version pill comparison
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFDCFCE7)),
                ),
                child: Text(
                  'Version ${info.storeVersion} (actuelle: ${info.currentVersion})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF15803D),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Description
              Text(
                info.releaseNotes?.isNotEmpty == true
                    ? info.releaseNotes!
                    : 'Une nouvelle version d\'Apothicare est disponible sur le store avec des améliorations de sécurité, de navigation et de nouvelles fonctionnalités.',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF4B5563),
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 22),

              // Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        _lastDismissedAt = DateTime.now();
                        Navigator.of(ctx, rootNavigator: true).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF6B7280),
                        side: const BorderSide(color: Color(0xFFE5E7EB)),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text(
                        'Plus tard',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx, rootNavigator: true).pop();
                        if (info.storeUrl != null && info.storeUrl!.isNotEmpty) {
                          final uri = Uri.parse(info.storeUrl!);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(LucideIcons.downloadCloud, size: 16),
                      label: const Text(
                        'Mettre à jour',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      _isDialogShowing = false;
    });
  }

  /// Compares semantic version numbers (e.g. "1.0.0" vs "1.0.2")
  static bool _isVersionOlder(String current, String target) {
    try {
      final cleanCurrent = current.split('+').first.trim();
      final cleanTarget = target.split('+').first.trim();

      final cParts = cleanCurrent.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final tParts = cleanTarget.split('.').map((e) => int.tryParse(e) ?? 0).toList();

      final maxLen = cParts.length > tParts.length ? cParts.length : tParts.length;
      while (cParts.length < maxLen) {
        cParts.add(0);
      }
      while (tParts.length < maxLen) {
        tParts.add(0);
      }

      for (int i = 0; i < maxLen; i++) {
        if (cParts[i] < tParts[i]) return true;
        if (cParts[i] > tParts[i]) return false;
      }
    } catch (_) {}
    return false;
  }
}
