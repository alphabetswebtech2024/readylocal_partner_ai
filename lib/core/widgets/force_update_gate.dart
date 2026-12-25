import 'dart:async';

import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/app_colors.dart';
import '../localization/locale_provider.dart';
import '../services/force_update_service.dart';

/// Root-level gate that enforces Play Store / App Store updates without allowing
/// the user to dismiss, skip, or navigate back past the update screen.
class ForceUpdateGate extends StatefulWidget {
  const ForceUpdateGate({
    super.key,
    required this.child,
    this.service,
    this.enabled,
  });

  final Widget child;
  final ForceUpdateService? service;

  /// Automatically disabled inside `flutter test` unless overridden; runs in both
  /// Studio debug builds and release/sideloaded builds so version checks can be
  /// verified immediately whenever `pubspec.yaml` is behind the live store version.
  final bool? enabled;

  @override
  State<ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends State<ForceUpdateGate> with WidgetsBindingObserver {
  late final ForceUpdateService _service = widget.service ?? ForceUpdateService();

  ForceUpdateStatus _status = ForceUpdateStatus.upToDate;
  bool _checking = false;
  bool _openingStore = false;
  DateTime? _lastUpToDateCheck;

  bool get _isEnabled {
    if (widget.enabled != null) return widget.enabled!;
    final isFlutterTest =
        WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');
    return !isFlutterTest;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_isEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runCheck(triggerAndroidImmediate: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    // Intercept hardware Back above Navigator so the update blocker cannot be skipped.
    if (_status.updateRequired) {
      return true;
    }
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isEnabled || state != AppLifecycleState.resumed) return;
    // Always re-verify immediately on resume when currently blocked; otherwise debounce.
    final last = _lastUpToDateCheck;
    if (!_status.updateRequired && last != null && DateTime.now().difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _runCheck(triggerAndroidImmediate: !_status.updateRequired);
  }

  Future<void> _runCheck({required bool triggerAndroidImmediate}) async {
    if (_checking) return;
    _checking = true;
    try {
      final result = await _service.checkForRequiredUpdate(
        triggerNativeAndroidImmediate: triggerAndroidImmediate,
      );
      if (!mounted) return;
      setState(() {
        _status = result;
        if (!result.updateRequired) {
          _lastUpToDateCheck = DateTime.now();
        }
      });
    } finally {
      _checking = false;
    }
  }

  Future<void> _onUpdatePressed() async {
    if (_openingStore) return;
    setState(() => _openingStore = true);
    try {
      if (_service.effectivePlatform == TargetPlatform.android && _status.immediateUpdateAllowed) {
        final result = await _service.triggerAndroidImmediateUpdate();
        if (!mounted) return;
        if (result == AppUpdateResult.success) {
          await _runCheck(triggerAndroidImmediate: false);
          return;
        }
      }

      final url = _status.storeUrl ??
          (_service.effectivePlatform == TargetPlatform.iOS
              ? ForceUpdateService.appStoreUrl
              : ForceUpdateService.playStoreUrl);
      final uri = Uri.parse(url);
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(L10n.current.forceUpdateStoreOpenFailed)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(L10n.current.forceUpdateStoreOpenFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _openingStore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_status.updateRequired) {
      return widget.child;
    }

    final l10n = L10n.current;

    return Stack(
      children: [
        ExcludeSemantics(
          excluding: true,
          child: FocusScope(
            canRequestFocus: false,
            child: IgnorePointer(
              ignoring: true,
              child: TickerMode(
                enabled: false,
                child: widget.child,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: PopScope(
            canPop: false,
            child: Material(
              color: AppColors.surface,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Spacer(),
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: AppColors.primaryTint,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.primaryTintBorder, width: 1.5),
                        ),
                        child: const Icon(
                          Icons.system_update_rounded,
                          size: 48,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        l10n.forceUpdateTitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l10n.forceUpdateMessage,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (_status.latestVersion != null && _status.latestVersion!.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            l10n.forceUpdateVersionLabel(_status.latestVersion!),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _openingStore ? null : _onUpdatePressed,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: _openingStore
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  l10n.forceUpdateButton,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
