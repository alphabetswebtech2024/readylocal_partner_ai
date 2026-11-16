import 'dart:convert';
import 'dart:developer' as developer;
import 'package:shared_preferences/shared_preferences.dart';

import '../di/service_locator.dart';
import '../network/api_constants.dart' as api;
import '../network/api_service.dart';
import '../provider/UserProvider.dart';
import '../session/app_session.dart';
import 'quick_location.dart';

class HubAreaModel {
  final String hubId;
  final String hubCode;
  final String hubName;
  final String city;
  final bool serviceable;
  final String areaId;
  final String areaName;
  final String matchedBy;
  final String place;

  const HubAreaModel({
    required this.hubId,
    required this.hubCode,
    required this.hubName,
    required this.city,
    required this.serviceable,
    required this.areaId,
    required this.areaName,
    required this.matchedBy,
    required this.place,
  });

  factory HubAreaModel.fromJson(Map<String, dynamic> json) {
    return HubAreaModel(
      hubId: (json['HubID'] ?? json['hubId'] ?? '').toString(),
      hubCode: (json['HubCode'] ?? json['hubCode'] ?? '').toString(),
      hubName: (json['HubName'] ?? json['hubName'] ?? '').toString(),
      city: (json['City'] ?? json['city'] ?? '').toString(),
      serviceable: json['serviceable'] == true,
      areaId: (json['AreaID'] ?? json['areaId'] ?? '').toString(),
      areaName: (json['AreaName'] ?? json['areaName'] ?? '').toString(),
      matchedBy: (json['matchedBy'] ?? '').toString(),
      place: (json['place'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'HubID': hubId,
    'HubCode': hubCode,
    'HubName': hubName,
    'City': city,
    'serviceable': serviceable,
    'AreaID': areaId,
    'AreaName': areaName,
    'matchedBy': matchedBy,
    'place': place,
  };
}

class HubAreaService {
  HubAreaService._();

  static const String defaultHubId = '69ce6cb853d0272907678254';
  static const String defaultAreaId = '69cf47f382f21472bfa83ae4';

  static const String _keyHubId = 'hub_id';
  static const String _keyAreaId = 'area_id';
  static const String _keyHubCode = 'hub_code';
  static const String _keyHubName = 'hub_name';
  static const String _keyAreaName = 'area_name';
  static const String _keyServiceable = 'hub_serviceable';
  static const String _keyUserLat = 'user_lat';
  static const String _keyUserLng = 'user_lng';
  static const String _keyUserCity = 'user_city';

  /// Returns the current dynamic HubID, falling back to SharedPreferences, then default.
  static Future<String> getHubId() async {
    if (AppSession.hubId.isNotEmpty) {
      return AppSession.hubId;
    }
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_keyHubId);
    if (cached != null && cached.isNotEmpty) {
      AppSession.hubId = cached;
      return cached;
    }
    return defaultHubId;
  }

  /// Returns the current dynamic AreaID, falling back to SharedPreferences, then default.
  static Future<String> getAreaId() async {
    if (AppSession.areaId.isNotEmpty) {
      return AppSession.areaId;
    }
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_keyAreaId);
    if (cached != null && cached.isNotEmpty) {
      AppSession.areaId = cached;
      return cached;
    }
    return defaultAreaId;
  }

  /// Persists coordinates to SharedPreferences and in-memory session.
  static Future<void> saveCoordinates({
    required String lat,
    required String lng,
    String? city,
  }) async {
    AppSession.userLat = lat;
    AppSession.userLng = lng;
    if (city != null && city.isNotEmpty) {
      AppSession.userCity = city;
    }

    final prefs = await SharedPreferences.getInstance();
    if (lat.isNotEmpty) await prefs.setString(_keyUserLat, lat);
    if (lng.isNotEmpty) await prefs.setString(_keyUserLng, lng);
    if (city != null && city.isNotEmpty) {
      await prefs.setString(_keyUserCity, city);
    }
  }

  /// Persists resolved HubAreaModel to SharedPreferences and in-memory session.
  static Future<void> saveHubAreaData(HubAreaModel model) async {
    AppSession.hubId = model.hubId;
    AppSession.areaId = model.areaId;
    AppSession.hubCode = model.hubCode;
    AppSession.hubName = model.hubName;
    AppSession.areaName = model.areaName;
    if (model.city.isNotEmpty) {
      AppSession.userCity = model.city;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHubId, model.hubId);
    await prefs.setString(_keyAreaId, model.areaId);
    await prefs.setString(_keyHubCode, model.hubCode);
    await prefs.setString(_keyHubName, model.hubName);
    await prefs.setString(_keyAreaName, model.areaName);
    await prefs.setBool(_keyServiceable, model.serviceable);
  }

  /// Calls resolveHubArea API and caches the response.
  static Future<HubAreaModel?> resolveHubArea({
    required String lat,
    required String lng,
    required String cityName,
    ApiService? apiService,
  }) async {
    try {
      final service = apiService ?? ServiceLocator.apiService;
      final payload = {
        'lat': lat,
        'lng': lng,
        'cityName': cityName,
      };

      developer.log("Calling resolveHubArea with: $payload");

      final response = await service.post(
        api.resolveHubArea,
        data: payload,
      );

      final dynamic raw = response.data;
      final Map<String, dynamic> data = raw is Map<String, dynamic>
          ? raw
          : (raw is String ? jsonDecode(raw) : <String, dynamic>{});

      developer.log("resolveHubArea response: $data");

      final status = (data['Status'] ?? '').toString().toUpperCase();
      final statusCode = data['StatusCode'] ?? data['statusCode'];

      if ((status == 'SUCCESS' || statusCode == 200) && data['data'] != null) {
        final hubData = Map<String, dynamic>.from(data['data'] as Map);
        final model = HubAreaModel.fromJson(hubData);
        await saveHubAreaData(model);
        await saveCoordinates(lat: lat, lng: lng, city: cityName);
        return model;
      }
    } catch (e, st) {
      developer.log("Failed to resolve HubArea: $e\n$st");
    }
    return null;
  }

  /// Ensures HubID and AreaID are resolved. If not present in memory or prefs,
  /// fetches using stored coordinates/city or current GPS.
  static Future<HubAreaModel?> ensureHubAreaResolved({ApiService? apiService}) async {
    final prefs = await SharedPreferences.getInstance();
    final cachedHubId = AppSession.hubId.isNotEmpty ? AppSession.hubId : prefs.getString(_keyHubId);
    final cachedAreaId = AppSession.areaId.isNotEmpty ? AppSession.areaId : prefs.getString(_keyAreaId);

    if (cachedHubId != null && cachedHubId.isNotEmpty && cachedAreaId != null && cachedAreaId.isNotEmpty) {
      AppSession.hubId = cachedHubId;
      AppSession.areaId = cachedAreaId;
      AppSession.hubCode = prefs.getString(_keyHubCode) ?? '';
      AppSession.hubName = prefs.getString(_keyHubName) ?? '';
      AppSession.areaName = prefs.getString(_keyAreaName) ?? '';
      return null;
    }

    String lat = AppSession.userLat.isNotEmpty ? AppSession.userLat : (prefs.getString(_keyUserLat) ?? '');
    String lng = AppSession.userLng.isNotEmpty ? AppSession.userLng : (prefs.getString(_keyUserLng) ?? '');
    String city = AppSession.userCity.isNotEmpty ? AppSession.userCity : (prefs.getString(_keyUserCity) ?? '');

    if (lat.isEmpty || lng.isEmpty || city.isEmpty) {
      final user = await UserProvider.getCurrentUser();
      if (user != null) {
        if (city.isEmpty) city = user.City;
        if (lat.isEmpty) lat = user.lat;
        if (lng.isEmpty) lng = user.lng;
      }
    }

    if (lat.isEmpty || lng.isEmpty) {
      try {
        final pos = await QuickLocation.get();
        if (pos != null) {
          lat = pos.latitude.toString();
          lng = pos.longitude.toString();
        }
      } catch (_) {}
    }

    if (city.isNotEmpty && lat.isNotEmpty && lng.isNotEmpty) {
      return await resolveHubArea(
        lat: lat,
        lng: lng,
        cityName: city,
        apiService: apiService,
      );
    }

    return null;
  }
}
