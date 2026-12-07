import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gotask_partner/app/providers/app_providers.dart';
import 'package:gotask_partner/app/router/app_router.dart';
import 'package:gotask_partner/app/router/route_names.dart';
import 'package:gotask_partner/core/di/service_locator.dart';
import 'package:gotask_partner/core/localization/locale_provider.dart';
import 'package:gotask_partner/core/models/User.dart';
import 'package:gotask_partner/core/network/api_result.dart';
import 'package:gotask_partner/core/provider/UserProvider.dart';
import 'package:gotask_partner/core/services/job_ring.dart';
import 'package:gotask_partner/core/session/app_session.dart';
import 'package:gotask_partner/core/theme/app_theme.dart';
import 'package:gotask_partner/features/otp_verification/domain/entities/otp_auth_entity.dart';
import 'package:gotask_partner/features/otp_verification/domain/repositories/otp_verification_repository.dart';
import 'package:gotask_partner/features/otp_verification/domain/usecases/resend_otp_usecase.dart';
import 'package:gotask_partner/features/otp_verification/domain/usecases/verify_otp_usecase.dart';
import 'package:gotask_partner/features/otp_verification/presentation/providers/otp_verification_provider.dart';
import 'package:gotask_partner/features/verified/presentation/screens/verified_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../test_screens/harness.dart' show FakeBackend, sampleUser, shotTheme;

class _FakeOtpRepo implements OtpVerificationRepository {
  final OtpAuthEntity entity;
  _FakeOtpRepo(this.entity);

  @override
  Future<ApiResult<OtpAuthEntity>> verifyOtp({required String mobileNumber, required String otp}) async =>
      ApiResult.success(entity);

  @override
  Future<ApiResult<bool>> resendOtp(String mobileNumber) async => const ApiResult.success(true);
}

Future<void> _bootLocal() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  JobRing.enabled = false;
  setupFirebaseCoreMocks();
  await Firebase.initializeApp();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'flutter.baseflow.com/geolocator',
    'flutter.baseflow.com/geolocator_android',
    'flutter.baseflow.com/permissions/methods',
    'razorpay_flutter',
    'plugins.flutter.io/firebase_analytics',
    'plugins.flutter.io/firebase_crashlytics',
    'plugins.flutter.io/firebase_messaging',
    'dexterous.com/flutter/local_notifications',
    'dev.fluttercommunity.plus/package_info',
    'plugins.it_nomads.com/flutter_secure_storage',
    'plugins.flutter.io/path_provider',
    for (var i = 0; i < 4; i++) 'plugins.flutter.io/google_maps_$i',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
  }
  const pigeon = 'dev.flutter.pigeon.firebase_analytics_platform_interface.FirebaseAnalyticsHostApi.';
  for (final method in ['setUserId', 'setUserProperty', 'logEvent', 'setCurrentScreen']) {
    messenger.setMockMessageHandler(
      '$pigeon$method',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  }
  messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) async {
    return call.method == 'create' ? 0 : null;
  });
  const fontsDir = '/Users/vishalrathod/fvm/default/bin/cache/artifacts/material_fonts/';
  if (Directory(fontsDir).existsSync()) {
    for (final fam in ['Roboto', 'FlutterTest']) {
      final loader = FontLoader(fam);
      for (final w in ['Regular', 'Medium', 'Bold']) {
        final f = File('${fontsDir}Roboto-$w.ttf');
        if (f.existsSync()) loader.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
      }
      await loader.load();
    }
    final iconFile = File('${fontsDir}MaterialIcons-Regular.otf');
    if (iconFile.existsSync()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.view(iconFile.readAsBytesSync().buffer)));
      await loader.load();
    }
  }
  for (final fam in ['NotoSans', 'NotoSansTelugu']) {
    final files = [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/$fam-$w.ttf',
    ].where((p) => File(p).existsSync()).toList();
    if (files.isNotEmpty) {
      final loader = FontLoader(fam);
      for (final p in files) {
        loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
      }
      await loader.load();
    }
  }
  SharedPreferences.setMockInitialValues({
    'user': jsonEncode(sampleUser),
    'auth_token': 'sample-token',
    'registrationFee': 499.0,
  });
  await ServiceLocator.init();
  ServiceLocator.apiClient.dio.interceptors.insert(0, FakeBackend());
}

Future<Widget> _localShell(Widget screen) async {
  final userProvider = UserProvider();
  await userProvider.loadUserFromPrefs();
  if (userProvider.userOrNull != null) AppSession.setUser(userProvider.userOrNull);
  final router = GoRouter(
    navigatorKey: AppSession.navigatorKey,
    initialLocation: '/shot',
    routes: [
      GoRoute(path: '/shot', builder: (_, _) => screen),
      GoRoute(path: '/:rest(.*)', builder: (_, _) => const Scaffold()),
    ],
  );
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: userProvider),
      ChangeNotifierProvider.value(value: LocaleProvider()..setLocale(const Locale('en'))),
      ...appProviders,
    ],
    child: Sizer(
      builder: (context, orientation, deviceType) => MaterialApp.router(
        theme: shotTheme(AppTheme.lightTheme),
        routerConfig: router,
        locale: const Locale('en'),
        supportedLocales: LocaleProvider.supported,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    ),
  );
}

Future<String?> _loginThenRead(WidgetTester tester, Map<String, dynamic> user, {String? savedTxn}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    'user': jsonEncode(user),
    'auth_token': 'sample-token',
    'TransactionID': ?savedTxn,
  });
  await tester.pumpWidget(await _localShell(const VerifiedScreen(navigateToProfile: false)));
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  final value = (await SharedPreferences.getInstance()).getString('TransactionID');
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
  return value;
}

Map<String, dynamic> _splashUser({bool documents = false}) => {
      '_id': 'sample-partner',
      'FirstName': 'Ravi',
      'LastName': 'Kumar',
      'Gender': 'Male',
      'Email': 'ravi.kumar@example.com',
      'MobileNumber': '9876543210',
      'isProfileUpdated': true,
      'Address': 'Plot 12',
      'City': 'Hyderabad',
      'State': 'Telangana',
      'PinCode': '500081',
      'skills': [
        {'moduleId': 'hs', 'moduleName': 'Home Services'},
      ],
      if (documents) 'AadharPicBack': 'https://example.com/back.jpg',
    };

List<String> _stack() => GoRouter.of(AppSession.navigatorKey.currentContext!)
    .routerDelegate
    .currentConfiguration
    .matches
    .map((m) => m.matchedLocation)
    .toList();

Future<void> _openSplash(WidgetTester tester, Map<String, dynamic> user, {Map<String, Object> prefs = const {}}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    'user': jsonEncode(user),
    'auth_token': 'sample-token',
    'registrationFee': 499.0,
    ...prefs,
  });
  final userProvider = UserProvider();
  await userProvider.loadUserFromPrefs();
  final router = AppRouter.createRouter(userProvider);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: userProvider),
      ChangeNotifierProvider.value(value: LocaleProvider()..setLocale(const Locale('en'))),
      ...appProviders,
    ],
    child: Sizer(
      builder: (context, orientation, deviceType) => MaterialApp.router(
        theme: shotTheme(AppTheme.lightTheme),
        routerConfig: router,
        locale: const Locale('en'),
        supportedLocales: LocaleProvider.supported,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    ),
  ));
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  setUpAll(_bootLocal);

  testWidgets('login of a partner with documents is remembered for the next app open', (tester) async {
    final user = {...sampleUser, 'AadharPicBack': 'https://example.com/back.jpg'};
    expect(await _loginThenRead(tester, user), 'LOGIN_VERIFIED');
  });

  testWidgets('login of a partner without documents saves nothing (fee screen still applies later)', (tester) async {
    final user = {...sampleUser}..remove('AadharPicBack');
    expect(await _loginThenRead(tester, user), isNull);
  });

  testWidgets('an existing payment id is never overwritten by login', (tester) async {
    final user = {...sampleUser, 'AadharPicBack': 'https://example.com/back.jpg'};
    expect(await _loginThenRead(tester, user, savedTxn: 'pay_ABC123'), 'pay_ABC123');
  });

  test('OTP verification immediately marks completed partner with documents as LOGIN_VERIFIED', () async {
    SharedPreferences.setMockInitialValues({'activationFeePending': true});
    final user = User.fromJson({...sampleUser, 'AadharPicBack': 'https://example.com/back.jpg'});
    final repo = _FakeOtpRepo(OtpAuthEntity(user: user, token: 'tok', isProfileComplete: true));
    final provider = OtpVerificationProvider(
      verifyOtpUseCase: VerifyOtpUseCase(repo),
      resendOtpUseCase: ResendOtpUseCase(repo),
      userProvider: UserProvider(),
    );

    final ok = await provider.verifyOtp(mobileNumber: '+919876543210', otp: '1234');
    expect(ok, isTrue);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('TransactionID'), 'LOGIN_VERIFIED');
    expect(prefs.getBool('activationFeePending'), isNull);
  });

  test('logout clears TransactionID, activationFeePending and registrationFee', () async {
    SharedPreferences.setMockInitialValues({
      'user': jsonEncode(sampleUser),
      'TransactionID': 'pay_ABC123',
      'activationFeePending': true,
      'registrationFee': 0.0,
      'draft_uploaded_documents': '{}',
    });

    await UserProvider.removeCurrentUser();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('user'), isNull);
    expect(prefs.getString('TransactionID'), isNull);
    expect(prefs.getBool('activationFeePending'), isNull);
    expect(prefs.getDouble('registrationFee'), isNull);
    expect(prefs.getString('draft_uploaded_documents'), isNull);
  });

  testWidgets('reopening after a login that reached Home opens Home, not the fee screen', (tester) async {
    await _openSplash(tester, _splashUser(documents: true), prefs: {'TransactionID': 'LOGIN_VERIFIED'});
    expect(_stack().last, AppRoutes.home);
    await _close(tester);
  });

  testWidgets('reopening after a free (waived) registration opens Home, not the fee screen', (tester) async {
    await _openSplash(tester, _splashUser(documents: true), prefs: {'TransactionID': 'FREE_REGISTRATION'});
    expect(_stack().last, AppRoutes.home);
    await _close(tester);
  });

  testWidgets('phone already affected by the bug (reached Home before) opens Home after update', (tester) async {
    await _openSplash(tester, _splashUser(documents: true), prefs: {'homeDashboard_sample-partner': '{}'});
    expect(_stack().last, AppRoutes.home);
    await _close(tester);
  });

  testWidgets('fee screen opened after documents still applies even if Home was reached before', (tester) async {
    await _openSplash(tester, _splashUser(documents: true),
        prefs: {'homeDashboard_sample-partner': '{}', 'activationFeePending': true});
    expect(_stack().last, AppRoutes.activationFee);
    await _close(tester);
  });

  testWidgets('reopening with documents but fee unpaid and no prior home opens Fee screen', (tester) async {
    await _openSplash(tester, _splashUser(documents: true));
    expect(_stack(), [AppRoutes.personalInfo, AppRoutes.selectService, AppRoutes.uploadDocs, AppRoutes.activationFee]);
    await _close(tester);
  });
}
