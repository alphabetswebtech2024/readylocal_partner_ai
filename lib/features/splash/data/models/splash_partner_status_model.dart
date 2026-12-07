import '../../domain/entities/splash_partner_status_entity.dart';

class SplashPartnerStatusModel extends SplashPartnerStatusEntity {
  const SplashPartnerStatusModel({
    required super.hasPaid,
    required super.registrationStatus,
    required super.transactionId,
  });

  factory SplashPartnerStatusModel.fromJson(Map<String, dynamic> json) {
    final status = (json['registrationStatus'] ?? '').toString().toUpperCase();
    final fee = json['registrationFee'];
    final serverTxn = fee is Map ? (fee['transactionId'] ?? '').toString() : '';
    // A recorded transaction (including FREE_REGISTRATION) also means registered.
    final isPaid = const {'PAID', 'COMPLETED', 'ACTIVE', 'SUCCESS', 'FREE', 'WAIVED'}.contains(status) ||
        serverTxn.isNotEmpty;
    final txnId = serverTxn.isNotEmpty ? serverTxn : 'PAID_ON_SERVER';

    return SplashPartnerStatusModel(
      hasPaid: isPaid,
      registrationStatus: status,
      transactionId: txnId,
    );
  }
}
