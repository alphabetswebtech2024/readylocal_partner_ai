enum PopupStep { jobDetail, confirmAccept, confirmReject, rejectReason }

class PopupConfig {
  final String requestId;
  final String customerName;
  final String fullAddress;
  final String formattedDate;
  final String timeSlot;
  final String status;
  final String mobile;
  final String paymentStatus;
  final List<Map<String, dynamic>> services;
  final Map<String, dynamic> pricing;
  final Map<String, dynamic>? apiData;

  const PopupConfig({
    required this.requestId,
    required this.customerName,
    required this.fullAddress,
    required this.formattedDate,
    required this.timeSlot,
    required this.status,
    required this.mobile,
    required this.paymentStatus,
    required this.services,
    required this.pricing,
    this.apiData,
  });

  /// Builds a [PopupConfig] from an optional push payload ([fcmData]) and the
  /// `getRequestDetails_pat` response ([apiData]), reading top-level `Amount`
  /// and `ServiceName` as well as nested `Pricing` / `Services` structures.
  factory PopupConfig.fromApiAndPush(
    Map<String, dynamic> fcmData,
    Map<String, dynamic>? apiData, {
    String defaultCustomerName = 'Customer',
    String defaultAddress = 'Address not provided',
    String defaultServiceName = 'Service Request',
    bool includeSentTime = true,
  }) {
    final customerName =
        apiData?['CustomerName']?.toString() ??
        fcmData['CustomerName']?.toString() ??
        defaultCustomerName;
    final address =
        apiData?['SourceAddress']?.toString() ??
        fcmData['Address']?.toString() ??
        defaultAddress;
    final reqDate =
        apiData?['AppointmentDate']?.toString() ??
        fcmData['RequestDate']?.toString() ??
        '';
    final reqTime =
        apiData?['AppointmentTime']?.toString() ??
        fcmData['Time']?.toString() ??
        '';

    final apiPricing = apiData?['Pricing'] is Map
        ? Map<String, dynamic>.from(apiData!['Pricing'] as Map)
        : null;
    final resolvedAmount = _firstPresentValue([
      apiData?['Amount'],
      apiPricing?['finalAmount'],
      apiPricing?['totalAmount'],
      fcmData['Price'],
      fcmData['Amount'],
    ]);

    final pricing = <String, dynamic>{
      ...?apiPricing,
      if (_isMissingValue(apiPricing?['totalAmount'])) 'totalAmount': resolvedAmount,
      if (_isMissingValue(apiPricing?['finalAmount'])) 'finalAmount': resolvedAmount,
    };

    final rawServices = apiData?['Services'];
    final List<Map<String, dynamic>> services;
    if (rawServices is List && rawServices.isNotEmpty) {
      services = List<Map<String, dynamic>>.from(rawServices);
    } else {
      final serviceName = _firstNonEmptyString([
        apiData?['ServiceName'],
        fcmData['ServiceName'],
      ], fallback: defaultServiceName);
      services = [
        {
          'Name': serviceName,
          'EstimatedPrice': resolvedAmount ?? 0,
        }
      ];
    }

    return PopupConfig(
      requestId:
          _firstNonEmptyString([
            apiData?['_id'],
            apiData?['RequestId'],
            apiData?['JobId'],
            fcmData['RequestID'],
          ]),
      customerName: customerName,
      fullAddress: apiData?['PinCode'] != null ? '$address - ${apiData!['PinCode']}' : address,
      formattedDate: reqDate.length > 12 ? _formatDate(reqDate) : reqDate,
      timeSlot: reqTime,
      status: _firstNonEmptyString([apiData?['Status'], apiData?['RequestStatus']]),
      mobile: apiData?['MobileNumber']?.toString() ?? '',
      paymentStatus: apiData?['Payment']?['Status']?.toString() ?? '',
      services: services,
      pricing: pricing,
      apiData: {
        ...?apiData,
        'Distance': apiData?['Distance'] ?? fcmData['Distance'],
        'Image': apiData?['Image'] ?? fcmData['Image'],
        'CustomerProfileImage':
            apiData?['CustomerProfileImage'] ?? fcmData['CustomerProfileImage'],
        if (includeSentTime && fcmData.containsKey('sentTime')) 'sentTime': fcmData['sentTime'],
      },
    );
  }

  static bool _isMissingValue(dynamic v) =>
      v == null || v.toString().trim().isEmpty;

  static dynamic _firstPresentValue(List<dynamic> candidates) {
    for (final v in candidates) {
      if (!_isMissingValue(v)) return v;
    }
    return null;
  }

  static String _firstNonEmptyString(List<dynamic> candidates, {String fallback = ''}) {
    for (final v in candidates) {
      final text = v?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  static String _formatDate(String raw) {
    try {
      final dt = DateTime.parse(raw);
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return raw;
    }
  }

  PopupConfig copyWith({
    String? requestId,
    String? customerName,
    String? fullAddress,
    String? formattedDate,
    String? timeSlot,
    String? status,
    String? mobile,
    String? paymentStatus,
    List<Map<String, dynamic>>? services,
    Map<String, dynamic>? pricing,
    Map<String, dynamic>? apiData,
  }) {
    return PopupConfig(
      requestId: requestId ?? this.requestId,
      customerName: customerName ?? this.customerName,
      fullAddress: fullAddress ?? this.fullAddress,
      formattedDate: formattedDate ?? this.formattedDate,
      timeSlot: timeSlot ?? this.timeSlot,
      status: status ?? this.status,
      mobile: mobile ?? this.mobile,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      services: services ?? this.services,
      pricing: pricing ?? this.pricing,
      apiData: apiData ?? this.apiData,
    );
  }
}
