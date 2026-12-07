import 'package:flutter_test/flutter_test.dart';
import 'package:gotask_partner/features/splash/data/models/splash_partner_status_model.dart';

void main() {
  SplashPartnerStatusModel parse(Map<String, dynamic> json) => SplashPartnerStatusModel.fromJson(json);

  test('paid statuses count as paid', () {
    for (final s in ['PAID', 'completed', 'Active', 'SUCCESS', 'FREE', 'WAIVED']) {
      expect(parse({'registrationStatus': s}).hasPaid, isTrue, reason: s);
    }
  });

  test('a recorded registration transaction counts as paid, including a free one', () {
    final m = parse({'registrationFee': {'transactionId': 'FREE_REGISTRATION'}});
    expect(m.hasPaid, isTrue);
    expect(m.transactionId, 'FREE_REGISTRATION');
  });

  test('no status and no transaction is not a confirmed payment', () {
    expect(parse({}).hasPaid, isFalse);
    expect(parse({'registrationStatus': 'PENDING'}).hasPaid, isFalse);
  });
}
