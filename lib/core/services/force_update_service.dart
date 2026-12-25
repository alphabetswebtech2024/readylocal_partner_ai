import 'dart:convert';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

class ForceUpdateStatus {
  const ForceUpdateStatus({
    required this.updateRequired,
    this.latestVersion,
    this.storeUrl,
    this.immediateUpdateAllowed = false,
  });

  static const ForceUpdateStatus upToDate = ForceUpdateStatus(updateRequired: false);

  final bool updateRequired;
  final String? latestVersion;
  final String? storeUrl;
  final bool immediateUpdateAllowed;
}

class ForceUpdateService {
  ForceUpdateService({
    TargetPlatform? platformOverride,
    Future<String> Function()? packageVersionOverride,
    Dio? dioOverride,
    Future<AppUpdateInfo> Function()? playCheckOverride,
    Future<AppUpdateResult> Function()? playImmediateUpdateOverride,
  })  : _platformOverride = platformOverride,
        _packageVersionOverride = packageVersionOverride,
        _dioOverride = dioOverride,
        _playCheckOverride = playCheckOverride,
        _playImmediateUpdateOverride = playImmediateUpdateOverride;

  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.readylocal.partner';
  static const String appStoreUrl =
      'https://apps.apple.com/in/app/readylocal-partner/id6824396021';
  static const String iosAppId = '6824396021';

  final TargetPlatform? _platformOverride;
  final Future<String> Function()? _packageVersionOverride;
  final Dio? _dioOverride;
  final Future<AppUpdateInfo> Function()? _playCheckOverride;
  final Future<AppUpdateResult> Function()? _playImmediateUpdateOverride;

  TargetPlatform get effectivePlatform => _platformOverride ?? defaultTargetPlatform;

  TargetPlatform get _platform => effectivePlatform;

  static String? get _playStorePackageId {
    final id = Uri.tryParse(playStoreUrl)?.queryParameters['id']?.trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }

  /// Extracts the live version string from a Google Play Store app details HTML page.
  /// Returns `null` for non-numeric values such as `"Varies with device"`.
  static String? extractPlayStoreVersion(String html) {
    final primary = RegExp(r'"141":\[\[\["(\d+\.\d+(?:\.\d+)*)"\]\]').firstMatch(html);
    if (primary != null) {
      return primary.group(1);
    }
    final fallback = RegExp(r'\[\[\["(\d+\.\d+(?:\.\d+)*)"\]\]').firstMatch(html);
    return fallback?.group(1);
  }

  Dio _createDio({Map<String, dynamic>? extraHeaders}) {
    return _dioOverride ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 6),
            receiveTimeout: const Duration(seconds: 6),
            headers: {
              'Cache-Control': 'no-cache',
              ...?extraHeaders,
            },
          ),
        );
  }

  /// Returns `true` strictly when [installed] is lower than [storeVersion].
  /// Newer builds (for example during App Store / Play Store review) return `false`.
  static bool isVersionLower(String installed, String storeVersion) {
    final installedParts = _parseVersionParts(installed);
    final storeParts = _parseVersionParts(storeVersion);
    if (installedParts.isEmpty || storeParts.isEmpty) return false;

    final maxLen = installedParts.length > storeParts.length
        ? installedParts.length
        : storeParts.length;
    for (var i = 0; i < maxLen; i++) {
      final a = i < installedParts.length ? installedParts[i] : 0;
      final b = i < storeParts.length ? storeParts[i] : 0;
      if (a < b) return true;
      if (a > b) return false;
    }
    return false;
  }

  static List<int> _parseVersionParts(String raw) {
    final cleaned = raw.trim().split('+').first.split('-').first.trim();
    if (cleaned.isEmpty) return const [];
    final parts = cleaned.split('.');
    final nums = <int>[];
    for (final p in parts) {
      final match = RegExp(r'^\d+').firstMatch(p.trim());
      if (match == null) return const [];
      nums.add(int.parse(match.group(0)!));
    }
    return nums;
  }

  Future<ForceUpdateStatus> checkForRequiredUpdate({bool triggerNativeAndroidImmediate = true}) async {
    if (kIsWeb && _platformOverride == null) {
      return ForceUpdateStatus.upToDate;
    }

    if (_platform == TargetPlatform.android) {
      return _checkAndroid(triggerNativeAndroidImmediate: triggerNativeAndroidImmediate);
    }

    if (_platform == TargetPlatform.iOS) {
      return _checkIos();
    }

    return ForceUpdateStatus.upToDate;
  }

  Future<ForceUpdateStatus> _checkAndroid({required bool triggerNativeAndroidImmediate}) async {
    try {
      final info = await (_playCheckOverride?.call() ?? InAppUpdate.checkForUpdate());
      final needsUpdate =
          info.updateAvailability == UpdateAvailability.updateAvailable ||
              info.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress;
      if (!needsUpdate) {
        return await _checkAndroidStoreFallback();
      }

      if (triggerNativeAndroidImmediate && info.immediateUpdateAllowed) {
        try {
          final result = await (_playImmediateUpdateOverride?.call() ??
              InAppUpdate.performImmediateUpdate());
          if (result == AppUpdateResult.success) {
            return ForceUpdateStatus.upToDate;
          }
        } catch (e) {
          developer.log('Android immediate update failed/cancelled: $e');
        }
      }

      return ForceUpdateStatus(
        updateRequired: true,
        storeUrl: playStoreUrl,
        immediateUpdateAllowed: info.immediateUpdateAllowed,
      );
    } catch (e) {
      // Sideloaded / debug / Studio builds without Play ownership throw ERROR_APP_NOT_OWNED;
      // fall back to checking the public Play Store listing before failing open.
      developer.log('Android InAppUpdate check skipped ($e); falling back to Play listing');
      return _checkAndroidStoreFallback();
    }
  }

  Future<ForceUpdateStatus> _checkAndroidStoreFallback() async {
    try {
      String? packageName = _playStorePackageId;
      String? installedVersion;
      if (_packageVersionOverride != null) {
        installedVersion = await _packageVersionOverride();
      } else {
        final info = await PackageInfo.fromPlatform();
        installedVersion = info.version;
        packageName ??= info.packageName;
      }

      if (packageName == null || packageName.isEmpty || installedVersion.isEmpty) {
        return ForceUpdateStatus.upToDate;
      }

      final storeVersion = await _fetchAndroidStoreVersion(packageName);
      if (storeVersion == null || storeVersion.isEmpty) {
        return ForceUpdateStatus.upToDate;
      }

      if (isVersionLower(installedVersion, storeVersion)) {
        return ForceUpdateStatus(
          updateRequired: true,
          latestVersion: storeVersion,
          storeUrl: playStoreUrl,
        );
      }
      return ForceUpdateStatus.upToDate;
    } catch (e) {
      developer.log('Android store fallback check skipped: $e');
      return ForceUpdateStatus.upToDate;
    }
  }

  Future<String?> _fetchAndroidStoreVersion(String packageName) async {
    final dio = _createDio(
      extraHeaders: const {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      },
    );
    final ts = DateTime.now().millisecondsSinceEpoch;

    for (final url in [
      'https://play.google.com/store/apps/details?id=$packageName&hl=en&gl=in&_=$ts',
      'https://play.google.com/store/apps/details?id=$packageName&hl=en&_=$ts',
    ]) {
      try {
        final response = await dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        );
        final html = response.data;
        if (html == null || html.isEmpty) continue;
        final version = extractPlayStoreVersion(html);
        if (version != null && version.isNotEmpty) {
          return version;
        }
      } catch (e) {
        developer.log('Play Store listing lookup failed for $url: $e');
      }
    }
    return null;
  }

  Future<AppUpdateResult?> triggerAndroidImmediateUpdate() async {
    try {
      final info = await (_playCheckOverride?.call() ?? InAppUpdate.checkForUpdate());
      if ((info.updateAvailability == UpdateAvailability.updateAvailable ||
              info.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress) &&
          info.immediateUpdateAllowed) {
        return await (_playImmediateUpdateOverride?.call() ??
            InAppUpdate.performImmediateUpdate());
      }
    } catch (e) {
      developer.log('triggerAndroidImmediateUpdate error: $e');
    }
    return null;
  }

  Future<ForceUpdateStatus> _checkIos() async {
    try {
      final installedVersion = _packageVersionOverride != null
          ? await _packageVersionOverride()
          : (await PackageInfo.fromPlatform()).version;

      final storeData = await _fetchIosStoreVersion();
      if (storeData == null || storeData.version.isEmpty) {
        return ForceUpdateStatus.upToDate;
      }

      if (isVersionLower(installedVersion, storeData.version)) {
        return ForceUpdateStatus(
          updateRequired: true,
          latestVersion: storeData.version,
          storeUrl: appStoreUrl,
        );
      }
      return ForceUpdateStatus.upToDate;
    } catch (e) {
      developer.log('iOS update check skipped: $e');
      return ForceUpdateStatus.upToDate;
    }
  }

  Future<({String version})?> _fetchIosStoreVersion() async {
    final dio = _createDio();
    final ts = DateTime.now().millisecondsSinceEpoch;

    for (final url in [
      'https://itunes.apple.com/lookup?id=$iosAppId&country=in&_=$ts',
      'https://itunes.apple.com/lookup?id=$iosAppId&_=$ts',
    ]) {
      try {
        final response = await dio.get(url);
        final raw = response.data is String ? jsonDecode(response.data as String) : response.data;
        if (raw is! Map) continue;
        final results = raw['results'];
        if (results is List && results.isNotEmpty && results.first is Map) {
          final first = results.first as Map;
          final version = (first['version'] ?? '').toString().trim();
          if (version.isNotEmpty) {
            return (version: version);
          }
        }
      } catch (e) {
        developer.log('iTunes lookup failed for $url: $e');
      }
    }
    return null;
  }

  @visibleForTesting
  static List<int> parseVersionPartsForTest(String raw) => _parseVersionParts(raw);
}
