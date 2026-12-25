import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gotask_partner/core/localization/locale_provider.dart';
import 'package:gotask_partner/core/services/force_update_service.dart';
import 'package:gotask_partner/core/widgets/force_update_gate.dart';
import 'package:in_app_update/in_app_update.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

Dio _mockDio(Future<ResponseBody> Function(RequestOptions options) handler) {
  return Dio()..httpClientAdapter = _StubAdapter(handler);
}

ResponseBody _jsonBody(Map<String, dynamic> data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

ResponseBody _htmlBody(String html, {int statusCode = 200}) {
  return ResponseBody.fromString(
    html,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['text/html'],
    },
  );
}

AppUpdateInfo _playInfo({
  required UpdateAvailability availability,
  bool immediateAllowed = true,
}) {
  return AppUpdateInfo(
    updateAvailability: availability,
    immediateUpdateAllowed: immediateAllowed,
    immediateAllowedPreconditions: const [],
    flexibleUpdateAllowed: false,
    flexibleAllowedPreconditions: const [],
    availableVersionCode: 25,
    installStatus: InstallStatus.unknown,
    packageName: 'com.readylocal.partner',
    clientVersionStalenessDays: 0,
    updatePriority: 5,
  );
}

void main() {
  group('ForceUpdateService.isVersionLower', () {
    test('compares numeric version segments accurately', () {
      expect(ForceUpdateService.isVersionLower('1.0.2', '1.0.3'), isTrue);
      expect(ForceUpdateService.isVersionLower('1.0.9', '1.0.10'), isTrue);
      expect(ForceUpdateService.isVersionLower('1.9.9', '2.0.0'), isTrue);
      expect(ForceUpdateService.isVersionLower('1.0', '1.0.1'), isTrue);
      expect(ForceUpdateService.isVersionLower('1.0.2+5', '1.0.3'), isTrue);
    });

    test('never blocks equal or newer versions (review safety)', () {
      expect(ForceUpdateService.isVersionLower('1.0.3', '1.0.3'), isFalse);
      expect(ForceUpdateService.isVersionLower('1.0.4', '1.0.3'), isFalse);
      expect(ForceUpdateService.isVersionLower('1.0.10', '1.0.9'), isFalse);
      expect(ForceUpdateService.isVersionLower('1.0.3', '1.0.3.0'), isFalse);
    });
  });

  group('iOS store lookup check', () {
    test('requires update when installed version is lower than App Store version', () async {
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.iOS,
        packageVersionOverride: () async => '1.0.2',
        dioOverride: _mockDio((_) async => _jsonBody({
              'resultCount': 1,
              'results': [
                {'version': '1.0.3'},
              ],
            })),
      );

      final status = await service.checkForRequiredUpdate();
      expect(status.updateRequired, isTrue);
      expect(status.latestVersion, '1.0.3');
      expect(status.storeUrl, ForceUpdateService.appStoreUrl);
    });

    test('does not block reviewer running newer version than live App Store', () async {
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.iOS,
        packageVersionOverride: () async => '1.0.4',
        dioOverride: _mockDio((_) async => _jsonBody({
              'resultCount': 1,
              'results': [
                {'version': '1.0.3'},
              ],
            })),
      );

      final status = await service.checkForRequiredUpdate();
      expect(status.updateRequired, isFalse);
    });

    test('falls back to global lookup if India storefront returns empty', () async {
      final requestedUrls = <String>[];
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.iOS,
        packageVersionOverride: () async => '1.0.2',
        dioOverride: _mockDio((options) async {
          requestedUrls.add(options.uri.toString());
          if (options.uri.queryParameters['country'] == 'in') {
            return _jsonBody({'resultCount': 0, 'results': []});
          }
          return _jsonBody({
            'resultCount': 1,
            'results': [
              {'version': '1.0.5'},
            ],
          });
        }),
      );

      final status = await service.checkForRequiredUpdate();
      expect(requestedUrls.length, 2);
      expect(status.updateRequired, isTrue);
      expect(status.latestVersion, '1.0.5');
    });

    test('fails open when network lookup fails', () async {
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.iOS,
        packageVersionOverride: () async => '1.0.2',
        dioOverride: _mockDio((options) async {
          throw DioException(requestOptions: options);
        }),
      );

      final status = await service.checkForRequiredUpdate();
      expect(status.updateRequired, isFalse);
    });
  });

  group('Android Play Store update check', () {
    test('returns upToDate when Play Core and listing report no update', () async {
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.android,
        playCheckOverride: () async => _playInfo(availability: UpdateAvailability.updateNotAvailable),
        packageVersionOverride: () async => '1.0.10',
        dioOverride: _mockDio((_) async => _htmlBody('..."141":[[["1.0.10"]]]...')),
      );

      final status = await service.checkForRequiredUpdate();
      expect(status.updateRequired, isFalse);
    });

    test('stays blocked if user cancels native Play immediate update', () async {
      var immediateCalled = false;
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.android,
        playCheckOverride: () async => _playInfo(availability: UpdateAvailability.updateAvailable),
        playImmediateUpdateOverride: () async {
          immediateCalled = true;
          return AppUpdateResult.userDeniedUpdate;
        },
      );

      final status = await service.checkForRequiredUpdate();
      expect(immediateCalled, isTrue);
      expect(status.updateRequired, isTrue);
      expect(status.storeUrl, ForceUpdateService.playStoreUrl);
      expect(status.immediateUpdateAllowed, isTrue);
    });

    test('resumes immediate update when developerTriggeredUpdateInProgress', () async {
      var immediateCalled = false;
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.android,
        playCheckOverride: () async =>
            _playInfo(availability: UpdateAvailability.developerTriggeredUpdateInProgress),
        playImmediateUpdateOverride: () async {
          immediateCalled = true;
          return AppUpdateResult.inAppUpdateFailed;
        },
      );

      final status = await service.checkForRequiredUpdate();
      expect(immediateCalled, isTrue);
      expect(status.updateRequired, isTrue);
    });

    test('extractPlayStoreVersion parses Play HTML and skips non-numeric text', () {
      expect(
        ForceUpdateService.extractPlayStoreVersion('..."141":[[["1.0.10"]],[[[37]]]]...'),
        '1.0.10',
      );
      expect(
        ForceUpdateService.extractPlayStoreVersion('...[[["2.4.1"]]]...'),
        '2.4.1',
      );
      expect(
        ForceUpdateService.extractPlayStoreVersion('..."141":[[["Varies with device"]]]...'),
        isNull,
      );
    });

    test('sideloaded/Studio APK blocks when Play Store web listing has newer version', () async {
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.android,
        playCheckOverride: () async => throw Exception('ERROR_APP_NOT_OWNED'),
        packageVersionOverride: () async => '1.0.9',
        dioOverride: _mockDio(
          (_) async => _htmlBody('..."141":[[["1.0.10"]],[[[37]],[[[26,"8.0"]]]]]...'),
        ),
      );

      final status = await service.checkForRequiredUpdate();
      expect(status.updateRequired, isTrue);
      expect(status.latestVersion, '1.0.10');
      expect(status.storeUrl, ForceUpdateService.playStoreUrl);
      expect(status.immediateUpdateAllowed, isFalse);
    });

    test('sideloaded/reviewer APK is not blocked when equal or newer than Play listing', () async {
      final html = '..."141":[[["1.0.10"]]]...';
      for (final installed in ['1.0.10', '1.0.11']) {
        final service = ForceUpdateService(
          platformOverride: TargetPlatform.android,
          playCheckOverride: () async => throw Exception('ERROR_APP_NOT_OWNED'),
          packageVersionOverride: () async => installed,
          dioOverride: _mockDio((_) async => _htmlBody(html)),
        );

        final status = await service.checkForRequiredUpdate();
        expect(status.updateRequired, isFalse);
      }
    });

    test('fails open when Play Store ownership error occurs and web fallback is offline', () async {
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.android,
        playCheckOverride: () async => throw Exception('ERROR_APP_NOT_OWNED'),
        packageVersionOverride: () async => '1.0.9',
        dioOverride: _mockDio((options) => Future.error(DioException(requestOptions: options))),
      );

      final status = await service.checkForRequiredUpdate();
      expect(status.updateRequired, isFalse);
    });
  });

  group('ForceUpdateGate widget', () {
    testWidgets('blocks app with non-skippable screen and ignores back button', (tester) async {
      var storeVersion = '1.0.3';
      final service = ForceUpdateService(
        platformOverride: TargetPlatform.iOS,
        packageVersionOverride: () async => '1.0.2',
        dioOverride: _mockDio((_) async => _jsonBody({
              'resultCount': 1,
              'results': [
                {'version': storeVersion},
              ],
            })),
      );

      var tappedUnderlying = false;
      LocaleProvider();

      await tester.pumpWidget(
        MaterialApp(
          home: ForceUpdateGate(
            enabled: true,
            service: service,
            child: Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => tappedUnderlying = true,
                  child: const Text('Underlying Button'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update Required'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Latest version: 1.0.3'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Later'), findsNothing);

      // Hardware back button must not dismiss the gate (handled/consumed -> true).
      final popped = await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Update Required'), findsOneWidget);
      expect(tappedUnderlying, isFalse);
      expect(popped, isTrue);

      // Resuming when still on old version keeps the blocker up.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Update Required'), findsOneWidget);

      // If store reports same/lower version (e.g. after update), blocker clears on resume.
      storeVersion = '1.0.2';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Update Required'), findsNothing);

      await tester.tap(find.text('Underlying Button'));
      expect(tappedUnderlying, isTrue);
    });
  });
}
