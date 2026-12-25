import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gotask_partner/core/localization/locale_provider.dart';
import 'package:gotask_partner/core/services/job_ring.dart';
import 'package:gotask_partner/core/utils/amount_formatter.dart';
import 'package:gotask_partner/features/notifications/domain/entities/notification_popup_config.dart';
import 'package:gotask_partner/features/notifications/presentation/providers/notification_popup_controller.dart';
import 'package:gotask_partner/features/notifications/presentation/widgets/notification_popup_widget.dart';

void main() {
  setUpAll(() {
    JobRing.enabled = false;
  });

  group('PopupConfig.fromApiAndPush', () {
    test('reads top-level Amount and ServiceName from getRequestDetails_pat', () {
      final config = PopupConfig.fromApiAndPush(
        {
          'RequestID': '6b2e92023ff0750002a19c63',
          'ServiceID': '6978ac4918b579533cfb8c50',
          'Distance': '1.8',
        },
        {
          'ServiceName': 'AC Repair',
          'MobileNumber': '9099695369',
          'CustomerName': 'keshav yadav',
          'SourceAddress': 'Chandi Bazar, Kadiawad, Jamnagar, Gujarat 361006, India',
          'AppointmentDate': '2026-12-26T00:00:00.000Z',
          'AppointmentTime': '2:30 PM',
          'RequestStatus': 'Pending',
          'JobId': '6b2e92033ff0750002a19c67',
          'RequestId': '6b2e92023ff0750002a19c63',
          'ServiceId': '6978ac4918b579533cfb8c50',
          'ServiceImage': 'https://readylocalserviceimages.s3.ap-south-1.amazonaws.com/73-1.png',
          'Amount': 215.2,
        },
      );

      expect(config.requestId, '6b2e92023ff0750002a19c63');
      expect(config.status, 'Pending');
      expect(config.pricing['finalAmount'], 215.2);
      expect(config.pricing['totalAmount'], 215.2);
      expect(config.services.first['Name'], 'AC Repair');
      expect(config.services.first['EstimatedPrice'], 215.2);
    });

    test('prefers nested Pricing when provided and falls back to fcmData Price otherwise', () {
      final nestedPricing = PopupConfig.fromApiAndPush(
        {'RequestID': 'r1', 'Price': '100'},
        {
          '_id': 'r1',
          'Amount': 215.2,
          'Pricing': {'finalAmount': 350, 'totalAmount': 400},
        },
      );
      expect(nestedPricing.pricing['finalAmount'], 350);
      expect(nestedPricing.pricing['totalAmount'], 400);

      final fcmFallback = PopupConfig.fromApiAndPush(
        {'RequestID': 'r2', 'Price': '499', 'ServiceName': 'Plumbing'},
        null,
      );
      expect(fcmFallback.pricing['finalAmount'], '499');
      expect(fcmFallback.services.first['Name'], 'Plumbing');
    });
  });

  group('formatRoundedAmount', () {
    test('rounds to nearest whole rupee for numbers, strings, and empty values', () {
      expect(formatRoundedAmount(215.2), '215');
      expect(formatRoundedAmount(215.6), '216');
      expect(formatRoundedAmount('215.5'), '216');
      expect(formatRoundedAmount(650), '650');
      expect(formatRoundedAmount(null), '0');
      expect(formatRoundedAmount(''), '0');
    });
  });

  group('NotificationPopup widget', () {
    testWidgets('displays rounded ₹215 when getRequestDetails_pat returns Amount 215.2', (tester) async {
      LocaleProvider();
      final config = PopupConfig.fromApiAndPush(
        {
          'RequestID': '6b2e92023ff0750002a19c63',
          'ServiceID': '6978ac4918b579533cfb8c50',
          'Distance': '1.8',
        },
        {
          'ServiceName': 'AC Repair',
          'MobileNumber': '9099695369',
          'CustomerName': 'keshav yadav',
          'SourceAddress': 'Chandi Bazar, Kadiawad, Jamnagar, Gujarat 361006, India',
          'AppointmentDate': '2026-12-26T00:00:00.000Z',
          'AppointmentTime': '2:30 PM',
          'RequestStatus': 'Pending',
          'JobId': '6b2e92033ff0750002a19c67',
          'RequestId': '6b2e92023ff0750002a19c63',
          'ServiceId': '6978ac4918b579533cfb8c50',
          'Amount': 215.2,
        },
      );

      final controller = NotificationPopupController()..open(config);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: LocaleProvider.supported,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: NotificationPopup(
              controller: controller,
              onAcceptConfirmed: () {},
              onRejectReasonSubmitted: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('₹215'), findsOneWidget);
      expect(find.text('AC Repair'), findsOneWidget);
      expect(find.text('₹0'), findsNothing);

      controller.close();
      await tester.pump();
      controller.dispose();
    });

    testWidgets('rounds 215.6 up to ₹216 and falls back to apiData Amount when pricing is empty', (tester) async {
      LocaleProvider();
      final controller = NotificationPopupController()
        ..open(const PopupConfig(
          requestId: 'r1',
          customerName: 'keshav yadav',
          fullAddress: 'Jamnagar',
          formattedDate: '26 Dec 2026',
          timeSlot: '2:30 PM',
          status: 'Pending',
          mobile: '9099695369',
          paymentStatus: '',
          services: [],
          pricing: {},
          apiData: {'Amount': 215.6, 'ServiceName': 'AC Repair'},
        ));

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: LocaleProvider.supported,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: NotificationPopup(
              controller: controller,
              onAcceptConfirmed: () {},
              onRejectReasonSubmitted: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('₹216'), findsOneWidget);
      expect(find.text('AC Repair'), findsOneWidget);
      expect(find.text('₹0'), findsNothing);

      controller.close();
      await tester.pump();
      controller.dispose();
    });
  });
}
