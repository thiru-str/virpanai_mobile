import 'package:dio/dio.dart';
import 'dart:typed_data';
import 'package:waioz/utility/app_config.dart';
import 'package:waioz/utility/shared_preferences_util.dart';

/// Small account-scoped cache for the lightweight EMI POS status response.
/// It also shares an in-flight request so the app shell and EMI POS page do
/// not issue the same request at the same time.
class MiniPosStatusCache {
  MiniPosStatusCache({this.ttl = const Duration(seconds: 30)});

  final Duration ttl;
  Map<String, dynamic>? _value;
  DateTime? _storedAt;
  String? _accountKey;
  Future<Map<String, dynamic>>? _inFlight;
  String? _inFlightAccountKey;

  Future<Map<String, dynamic>> load({
    required String accountKey,
    required Future<Map<String, dynamic>> Function() fetch,
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now();
    final value = _value;
    final storedAt = _storedAt;
    if (!forceRefresh &&
        value != null &&
        storedAt != null &&
        _accountKey == accountKey &&
        now.difference(storedAt) < ttl) {
      return Map<String, dynamic>.from(value);
    }

    final inFlight = _inFlight;
    if (inFlight != null && _inFlightAccountKey == accountKey) {
      return Map<String, dynamic>.from(await inFlight);
    }

    final request = fetch();
    _inFlight = request;
    _inFlightAccountKey = accountKey;
    try {
      final result = await request;
      // A request for another signed-in account may have started while this
      // one was running. Never let the older response replace its cache.
      if (identical(_inFlight, request)) {
        _value = Map<String, dynamic>.from(result);
        _storedAt = DateTime.now();
        _accountKey = accountKey;
      }
      return Map<String, dynamic>.from(result);
    } finally {
      if (identical(_inFlight, request)) {
        _inFlight = null;
        _inFlightAccountKey = null;
      }
    }
  }

  void clear() {
    _value = null;
    _storedAt = null;
    _accountKey = null;
    _inFlight = null;
    _inFlightAccountKey = null;
  }
}

/// Dedicated MiniPOS client. It deliberately does not use ApiService because
/// that client logs request headers and bodies, which is unsafe for bank/KYC
/// and end-customer checkout data.
class MiniPosService {
  MiniPosService._();
  static final MiniPosService instance = MiniPosService._();

  final Dio _dio = Dio(BaseOptions(
    baseUrl: AppConfig.baseUrl,
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 30),
    headers: const {'Content-Type': 'application/json'},
  ));
  final MiniPosStatusCache _statusCache = MiniPosStatusCache();

  Future<Options> _options() async {
    final prefs = SharedPreferencesUtil();
    final token = await prefs.getString('token');
    final publishableKey = await prefs.getString('publishable_key');
    return Options(headers: {
      if (token?.isNotEmpty == true) 'Authorization': 'Bearer $token',
      if (publishableKey?.isNotEmpty == true)
        'x-publishable-api-key': publishableKey,
    });
  }

  Never _throw(DioException error) {
    final data = error.response?.data;
    final rawMessage = data is Map && data['message'] is String
        ? data['message'] as String
        : 'EZY EMI request failed. Please try again.';
    final message = rawMessage.replaceAll(
      RegExp(r'\b(?:mini|emi)\s?pos\b', caseSensitive: false),
      'EZY EMI',
    );
    throw MiniPosException(message, error.response?.statusCode);
  }

  Future<Map<String, dynamic>> get(String path,
      {Map<String, dynamic>? query}) async {
    try {
      final response = await _dio.get(path,
          queryParameters: query, options: await _options());
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (error) {
      _throw(error);
    }
  }

  Future<Map<String, dynamic>> getMiniPosStatus({
    bool forceRefresh = false,
  }) async {
    final options = await _options();
    final headers = options.headers ?? const <String, dynamic>{};
    final accountKey =
        '${headers['Authorization'] ?? ''}|${headers['x-publishable-api-key'] ?? ''}';
    return _statusCache.load(
      accountKey: accountKey,
      forceRefresh: forceRefresh,
      fetch: () async {
        try {
          final response = await _dio.get('minipos/status', options: options);
          return Map<String, dynamic>.from(response.data as Map);
        } on DioException catch (error) {
          _throw(error);
        }
      },
    );
  }

  void clearMiniPosStatusCache() => _statusCache.clear();

  Future<Map<String, dynamic>> post(String path,
      [Map<String, dynamic>? data]) async {
    try {
      final response = await _dio.post(path,
          data: data ?? <String, dynamic>{}, options: await _options());
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (error) {
      _throw(error);
    }
  }

  Future<Map<String, dynamic>> put(String path,
      [Map<String, dynamic>? data]) async {
    try {
      final response = await _dio.put(path,
          data: data ?? <String, dynamic>{}, options: await _options());
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (error) {
      _throw(error);
    }
  }

  Future<Map<String, dynamic>> patch(String path,
      [Map<String, dynamic>? data]) async {
    try {
      final response = await _dio.patch(path,
          data: data ?? <String, dynamic>{}, options: await _options());
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (error) {
      _throw(error);
    }
  }

  Future<Map<String, dynamic>> delete(String path) async {
    try {
      final response = await _dio.delete(path, options: await _options());
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (error) {
      _throw(error);
    }
  }

  Future<Uint8List> download(String path) async {
    try {
      final auth = await _options();
      final response = await _dio.get<List<int>>(path,
          options: Options(
            headers: auth.headers,
            responseType: ResponseType.bytes,
          ));
      return Uint8List.fromList(response.data ?? const <int>[]);
    } on DioException catch (error) {
      _throw(error);
    }
  }
}

class MiniPosException implements Exception {
  final String message;
  final int? statusCode;
  const MiniPosException(this.message, [this.statusCode]);
  @override
  String toString() => message;
}
