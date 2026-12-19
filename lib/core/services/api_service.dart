import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:http/http.dart' as http;

import 'package:image_picker/image_picker.dart';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../error/exceptions.dart';
import '../navigation/app_router.dart';

class ApiService {
  late final Dio _dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      headers: const {
        'Accept': 'application/json',
      },
    ),
  )..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await getToken();

          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }

          handler.next(options);
        },
      ),
    );

  static String get baseUrl => AppConfig.baseUrl;

  static String get storageUrl => AppConfig.baseStorageUrl;

  static const String _tokenKey = 'access_token';

  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  // ── Konversi path relatif ke full URL ──────────────────────────────────────
  //
  // Backend Laravel mengembalikan URL gambar sebagai full URL seperti:
  //   http://127.0.0.1:8000/storage/courses/xxx.jpg
  //
  // Di emulator Android, 127.0.0.1 tidak bisa diakses — harus 10.0.2.2.
  // Di physical device, harus pakai IP LAN PC host.
  // Fungsi ini menormalisasi semua URL relatif maupun absolut ke domain
  // yang dikonfigurasi di AppConfig.baseOrigin (sesuai environment aktif).
  static String toFullUrl(String? path) {
    if (path == null) return '';
    var url = path.trim().replaceAll(r'\/', '/').replaceAll(r'\', '/');
    if (url.isEmpty) return '';

    // Bersihkan format string array JSON seperti '["courses/xxx.jpg"]' atau '"courses/xxx.jpg"'
    if (url.startsWith('["') && url.endsWith('"]')) {
      url = url.substring(2, url.length - 2).trim();
    } else if (url.startsWith("['") && url.endsWith("']")) {
      url = url.substring(2, url.length - 2).trim();
    } else if (url.startsWith('[') && url.endsWith(']')) {
      url = url.substring(1, url.length - 1).replaceAll('"', '').replaceAll("'", '').trim();
    }
    if ((url.startsWith('"') && url.endsWith('"')) || (url.startsWith("'") && url.endsWith("'"))) {
      url = url.substring(1, url.length - 1).trim();
    }
    if (url.isEmpty) return '';

    final origin = AppConfig.baseOrigin; // e.g. https://skilloka.my.id atau http://10.0.2.2:8000

    // Jika URL sudah menggunakan baseOrigin yang benar — kembalikan apa adanya
    if (url.startsWith(origin)) return url;

    // Pastikan HTTPS untuk domain skilloka.my.id jika server aktif menggunakan HTTPS
    if (url.startsWith('http://skilloka.my.id') && origin.startsWith('https://skilloka.my.id')) {
      url = url.replaceFirst('http://skilloka.my.id', 'https://skilloka.my.id');
      if (url.startsWith(origin)) return url;
    }

    // Jika sedang mode local (devLocal / devDevice), rewrite URL remote skilloka.my.id ke origin lokal
    if (AppConfig.isLocal && (url.startsWith('https://skilloka.my.id') || url.startsWith('http://skilloka.my.id'))) {
      return url.replaceFirst(RegExp(r'^https?://skilloka\.my\.id'), origin);
    }

    // Ganti domain lokal apapun (127.0.0.1:8000, localhost:8000, 10.0.2.2:8000, 192.168.x.x:8000)
    // ke baseOrigin yang aktif saat ini.
    final localPattern = RegExp(r'^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2|192\.168\.\d+\.\d+)(:\d+)?');
    if (localPattern.hasMatch(url)) {
      return url.replaceFirst(localPattern, origin);
    }

    // URL absolut eksternal (Unsplash, HTTPS production, dsb) — biarkan apa adanya
    if (url.startsWith('http://') || url.startsWith('https://')) return url;

    // Bersihkan prefix 'public/' jika ada
    if (url.startsWith('public/')) url = url.substring(7);
    if (url.startsWith('/public/')) url = url.substring(8);

    // Path relatif: /storage/... atau storage/...
    if (url.startsWith('/storage/')) return '$origin$url';
    if (url.startsWith('storage/')) return '$origin/$url';

    // Path lainnya (misal: 'courses/xxx.jpg' atau 'lpks/xxx.png')
    final clean = url.startsWith('/') ? url.substring(1) : url;
    return '$origin/storage/$clean';
  }

  // ── Token Helpers ──────────────────────────────────────────────────────────

  Future<void> saveToken(String token) async {
    await _secureStorage.write(
      key: _tokenKey,
      value: token,
    );
  }

  Future<String?> getToken() async {
    return await _secureStorage.read(
      key: _tokenKey,
    );
  }

  Future<void> removeToken() async {
    await _secureStorage.delete(
      key: _tokenKey,
    );
  }

  Future<void> logout() async {
    await removeToken();

    AppRouter.router.go(
      AppRouter.login,
    );
  }

  // ── Headers ────────────────────────────────────────────────────────────────

  Future<Map<String, String>> _authHeaders() async {
    final token = await getToken();

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null)
        'Authorization': 'Bearer $token',
    };
  }

  Map<String, String> get _publicHeaders => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  // ── Response Handler ───────────────────────────────────────────────────────

  Map<String, dynamic> _handleResponse(
    http.Response response,
  ) {
    try {
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 ||
          response.statusCode == 201) {
        return {
          'success': true,
          'data': data,
        };
      } else if (response.statusCode == 401) {
        removeToken();

        AppRouter.router.go(
          AppRouter.login,
        );

        return {
          'success': false,
          'message':
              'Sesi habis. Silakan login kembali.',
        };
      } else {
        final rawMsg = (data is Map ? data['message'] : null)?.toString();
        final msg = AppExceptionHandler.friendlyHttpMessage(
          response.statusCode,
          rawMessage: rawMsg,
        );
        return {
          'success': false,
          'statusCode': response.statusCode,
          'message': msg,
        };
      }
    } catch (_) {
      return {
        'success': false,
        'statusCode': response.statusCode,
        'message': AppExceptionHandler.friendlyHttpMessage(response.statusCode),
      };
    }
  }

  // ── AUTH ───────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> register(
    String name,
    String phone,
  ) async {
    try {
      final r = await http
          .post(
            Uri.parse(
              '$baseUrl/auth/register',
            ),
            headers: _publicHeaders,
            body: jsonEncode({
              'name': name,
              'phone': phone,
            }),
          )
          .timeout(
        const Duration(seconds: 15),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout."}',
          408,
        ),
      );

      return _handleResponse(r);
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> requestOtp(
    String phone, {
    String channel = 'whatsapp',
  }) async {
    try {
      final body = jsonEncode({'phone': phone, 'channel': channel});
      var r = await http.post(Uri.parse('$baseUrl/auth/request-otp'),
          headers: _publicHeaders,
          body: body).timeout(
        const Duration(seconds: 15),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout. Server tidak merespons."}',
          408,
        ),
      );
      if (r.statusCode == 404) {
        // Fallback ke endpoint PRD v2 /auth/otp/request
        r = await http.post(Uri.parse('$baseUrl/auth/otp/request'),
            headers: _publicHeaders, body: body);
      }
      return _handleResponse(r);
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> verifyOtp(
    String phone,
    String otp,
  ) async {
    try {
      final body = jsonEncode({
        'phone': phone,
        'otp_code': otp,
        'otp': otp,
      });
      var r = await http.post(Uri.parse('$baseUrl/auth/verify-otp'),
          headers: _publicHeaders,
          body: body).timeout(
        const Duration(seconds: 15),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout. Server tidak merespons."}',
          408,
        ),
      );
      if (r.statusCode == 404) {
        // Fallback ke endpoint PRD v2 /auth/otp/verify
        r = await http.post(Uri.parse('$baseUrl/auth/otp/verify'),
            headers: _publicHeaders, body: body);
      }
      final result = _handleResponse(r);

      if (result['success']) {
        final d = result['data'];

        final token =
            d['token'] ??
            d['access_token'] ??
            d['data']?['token'] ??
            d['data']?['access_token'];

        if (token != null) {
          await saveToken(token);
        }
      }

      return result;
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── PROFILE ────────────────────────────────────────────────────────────────

 Future<Map<String, dynamic>> getProfile() async {
  try {
    final token = await getToken();

    if (token == null || token.isEmpty) {
      return {
        'success': false,
        'unauthorized': true,
        'statusCode': 401,
        'message': 'Token tidak ditemukan.',
      };
    }

    final response = await _dio.get(
      '/profile',
      options: Options(
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    ).timeout(const Duration(seconds: 12));

    return {
      'success': true,
      'data': response.data,
    };
  } on DioException catch (e) {
    final statusCode = e.response?.statusCode;
    final responseData = e.response?.data;

    String message = 'Gagal memuat profil';
    if (responseData is Map && responseData['message'] != null) {
      message = responseData['message'].toString();
    }

    final isNetworkError = statusCode == null ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.connectionError;

    return {
      'success': false,
      'statusCode': statusCode,
      'unauthorized': statusCode == 401,
      'isNetworkError': isNetworkError,
      'message': message,
    };
  } on TimeoutException {
    return {
      'success': false,
      'isNetworkError': true,
      'message': 'Koneksi timeout.',
    };
  } catch (e) {
    return {
      'success': false,
      'isNetworkError': true,
      'message': AppExceptionHandler.getFriendlyMessage(e),
    };
  }
}

  // ── UPDATE PROFILE ─────────────────────────────────────────────────────────

  // ── UPDATE PROFILE ─────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> updateProfile({
    required String name,
    required String phone,
    String? email,
    String? address,
    String? gender,
    String? birthDate,
    String? avatarType,
    String? avatarId,
    String? frameId,
  }) async {
    try {
      final response = await _dio.put(
        '/user/profile',
        data: {
          'name': name,
          'phone': phone,
          if (email != null) 'email': email,
          if (address != null) 'address': address,
          if (gender != null) 'gender': gender,
          if (birthDate != null) 'birth_date': birthDate,
          if (avatarType != null) 'avatar_type': avatarType,
          if (avatarId != null || avatarType == 'photo')
            'avatar_id': avatarId,
          if (frameId != null) 'frame_id': frameId,
        },
      );

      return {
        'success': true,
        'data': response.data,
      };
    } on DioException catch (e) {
      final respData = e.response?.data;
      final serverMsg = respData is Map ? respData['message']?.toString() : null;
      return {
        'success': false,
        'message': AppExceptionHandler.friendlyHttpMessage(
          e.response?.statusCode,
          rawMessage: serverMsg,
          fallback: 'Gagal memperbarui profil. Silakan coba lagi.',
        ),
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.getFriendlyMessage(e),
      };
    }
  }


  // ── UPLOAD FOTO PROFIL ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> uploadProfilePhoto(
    XFile imageFile,
  ) async {
    try {
      final bytes = await imageFile.readAsBytes();

      final formData = FormData.fromMap({
        'photo': MultipartFile.fromBytes(
          bytes,
          filename: imageFile.name,
        ),
      });

      final response = await _dio.post(
        '/user/profile/photo',
        data: formData,
      );

      return {
        'success': true,
        'data': response.data,
      };
    } on DioException catch (e) {
      final respData = e.response?.data;
      final serverMsg = respData is Map ? respData['message']?.toString() : null;
      return {
        'success': false,
        'message': AppExceptionHandler.friendlyHttpMessage(
          e.response?.statusCode,
          rawMessage: serverMsg,
          fallback: 'Gagal mengunggah foto. Silakan coba lagi.',
        ),
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.getFriendlyMessage(e),
      };
    }
  }

  // ── LPK ────────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getLpks({
    String? search,
    String? category,
    String? location,
    int perPage = 50,
  }) async {
    try {
      final q = <String, String>{
        'per_page': perPage.toString(),
      };

      if (search?.isNotEmpty == true) {
        q['search'] = search!;
      }

      if (category?.isNotEmpty == true) {
        q['category'] = category!;
      }

      if (location?.isNotEmpty == true) {
        q['location'] = location!;
      }

      final uri = Uri.parse(
        '$baseUrl/lpks',
      ).replace(
        queryParameters: q,
      );

      final r = await http
          .get(
            uri,
            headers: _publicHeaders,
          )
          .timeout(
        const Duration(seconds: 15),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout."}',
          408,
        ),
      );

      return _handleResponse(r);
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getLpkDetail(
    String lpkId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/lpks/$lpkId',
        ),
        headers: _publicHeaders,
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── COURSES ────────────────────────────────────────────────────────────────

  /// Autocomplete pencarian kursus & LPK secara instan saat mengetik
  /// Endpoint: /api/courses/autocomplete?q={keyword}
  Future<Map<String, dynamic>> getCourseAutocomplete(String query) async {
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) {
      return {
        'success': true,
        'data': {
          'query': '',
          'suggestions': <Map<String, dynamic>>[],
          'courses': <dynamic>[],
          'lpks': <dynamic>[],
        },
      };
    }

    try {
      final uri = Uri.parse('$baseUrl/courses/autocomplete').replace(
        queryParameters: {'q': cleanQ},
      );
      final r = await http.get(uri, headers: _publicHeaders).timeout(
        const Duration(seconds: 8),
      );

      if (r.statusCode == 200) {
        final parsed = _handleResponse(r);
        if (parsed['success'] == true) return parsed;
      }
    } catch (_) {
      // Graceful fallback
    }

    // Fallback cerdas jika endpoint autocomplete di server offline/error
    try {
      final fallbackRes = await getCourses(search: cleanQ);
      if (fallbackRes['success'] == true) {
        final rawData = fallbackRes['data'];
        List<dynamic> list = [];
        if (rawData is List) list = rawData;
        if (rawData is Map) {
          final d = rawData['data'];
          if (d is List) list = d;
        }

        final suggestions = <Map<String, dynamic>>[];
        for (final item in list.take(6)) {
          if (item is Map) {
            final cat = item['category'] is Map ? item['category']['name'] : null;
            final lpk = item['lpk'] is Map ? item['lpk']['name'] : null;
            suggestions.add({
              'type': 'course',
              'id': item['id'],
              'title': item['title'] ?? 'Kursus',
              'subtitle': '${cat ?? 'Pelatihan'} • ${lpk ?? 'LPK Mitra'}',
              'category': cat,
              'lpk_name': lpk,
            });
          }
        }

        return {
          'success': true,
          'data': {
            'query': cleanQ,
            'suggestions': suggestions,
            'courses': list.take(6).toList(),
            'lpks': <dynamic>[],
          },
        };
      }
    } catch (_) {}

    return {
      'success': true,
      'data': {
        'query': cleanQ,
        'suggestions': <Map<String, dynamic>>[],
        'courses': <dynamic>[],
        'lpks': <dynamic>[],
      },
    };
  }

  /// Pencarian kursus dengan parameter lengkap
  /// Endpoint: /api/courses/search?q={query}&category={category}
  Future<Map<String, dynamic>> searchCourses({
    required String query,
    String? category,
    String? level,
    String? jenjang,
    int perPage = 15,
  }) async {
    final cleanQ = query.trim();
    final qParams = <String, String>{
      if (cleanQ.isNotEmpty) 'q': cleanQ,
      if (cleanQ.isNotEmpty) 'search': cleanQ,
      if (category != null && category.isNotEmpty) 'category': category,
      if (level != null && level.isNotEmpty) 'level': level,
      if (jenjang != null && jenjang.isNotEmpty) 'jenjang': jenjang,
      'per_page': perPage.toString(),
    };

    try {
      final uri = Uri.parse('$baseUrl/courses/search').replace(queryParameters: qParams);
      final r = await http.get(uri, headers: _publicHeaders).timeout(
        const Duration(seconds: 12),
      );

      if (r.statusCode == 200) {
        final parsed = _handleResponse(r);
        if (parsed['success'] == true) return parsed;
      }
    } catch (_) {
      // Fallback ke /courses?search=...
    }

    return getCourses(
      search: cleanQ,
      category: category,
    );
  }

  Future<Map<String, dynamic>> getCourses({
    String? search,
    String? category,
    String? lpkId,
  }) async {
    try {
      final q = <String, String>{};

      if (search?.isNotEmpty == true) {
        q['search'] = search!;
      }

      if (category?.isNotEmpty == true) {
        q['category'] = category!;
      }

      if (lpkId?.isNotEmpty == true) {
        q['lpk_id'] = lpkId!;
      }

      final uri = Uri.parse(
        '$baseUrl/courses',
      ).replace(
        queryParameters: q,
      );

      final r = await http
          .get(
            uri,
            headers: _publicHeaders,
          )
          .timeout(
        const Duration(seconds: 15),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout."}',
          408,
        ),
      );

      return _handleResponse(r);
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getCourseDetail(
    String courseId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/courses/$courseId',
        ),
        headers: _publicHeaders,
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── BOOKINGS ───────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getBookings() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/bookings',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> createBooking({
    required String courseId,
    required String scheduleId,
  }) async {
    try {
      final r = await http.post(
        Uri.parse(
          '$baseUrl/bookings',
        ),
        headers: await _authHeaders(),
        body: jsonEncode({
          'course_id': courseId,
          'schedule_id': scheduleId,
        }),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> cancelBooking(
    String bookingId,
  ) async {
    try {
      final uri = Uri.parse('$baseUrl/bookings/$bookingId/cancel');
      final headers = await _authHeaders();
      var r = await http.post(uri, headers: headers);
      if (r.statusCode == 405) {
        // Fallback jika backend lama memakai PATCH
        r = await http.patch(uri, headers: headers);
      }
      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── CERTIFICATES ───────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getCertificates() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/user/certificates',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── FAVORITES ──────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getFavorites() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/favorites',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> toggleFavorite({
    required String courseId,
  }) async {
    try {
      final r = await http.post(
        Uri.parse(
          '$baseUrl/favorites/$courseId',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }
    // ── CATEGORIES & LOCATIONS ────────────────────────────────────────────────

  Future<Map<String, dynamic>> getCategories() async {
    try {
      final r = await http
          .get(
            Uri.parse(
              '$baseUrl/categories',
            ),
            headers: _publicHeaders,
          )
          .timeout(
        const Duration(seconds: 10),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout."}',
          408,
        ),
      );

      return _handleResponse(r);
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getLocations() async {
    try {
      final r = await http
          .get(
            Uri.parse(
              '$baseUrl/locations',
            ),
            headers: _publicHeaders,
          )
          .timeout(
        const Duration(seconds: 10),
        onTimeout: () => http.Response(
          '{"message":"Koneksi timeout."}',
          408,
        ),
      );

      return _handleResponse(r);
    } on http.ClientException {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── EDUCATION PROFILE ──────────────────────────────────────────────────────

  Future<Map<String, dynamic>> updateEducationProfile({
    required String educationLevel,
    required String major,
    String? institutionName,
    String? graduationYear,
    String? careerGoal,
    String? preferredLocation,
  }) async {
    try {
      final r = await http.put(
        Uri.parse(
          '$baseUrl/profile/education',
        ),
        headers: await _authHeaders(),
        body: jsonEncode({
          'education_level': educationLevel,
          'major': major,
          if (institutionName != null)
            'institution_name': institutionName,
          if (graduationYear != null)
            'graduation_year': graduationYear,
          if (careerGoal != null)
            'career_goal': careerGoal,
          if (preferredLocation != null)
            'preferred_location': preferredLocation,
        }),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── RECOMMENDATIONS ────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getRecommendations() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/recommendations',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── MY COURSES ─────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getMyCourses() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/my-courses',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getCourseContent(
    String courseId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/my-courses/$courseId/content',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getCourseAttendance(
    String courseId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/my-courses/$courseId/attendance',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getCourseCertificate(
    String courseId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/my-courses/$courseId/certificate',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── BOOKING PAYMENT ────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getBookingPayment(
    String bookingId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/bookings/$bookingId/payment',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> createBookingPayment({
    required String bookingId,
    required String paymentMethod,
  }) async {
    try {
      final headers = await _authHeaders();
      // 1. Coba endpoint standar PRD & REST: /bookings/{id}/payment
      var r = await http
          .post(
            Uri.parse('$baseUrl/bookings/$bookingId/payment'),
            headers: headers,
            body: jsonEncode({
              'payment_method': paymentMethod,
            }),
          )
          .timeout(const Duration(seconds: 20));

      // 2. Fallback hanya jika route utama tidak tersedia (404/405)
      if (r.statusCode == 404 || r.statusCode == 405) {
        r = await http
            .post(
              Uri.parse('$baseUrl/payment/create-transaction'),
              headers: headers,
              body: jsonEncode({
                'order_id': bookingId,
                'booking_id': bookingId,
                'payment_method': paymentMethod,
              }),
            )
            .timeout(const Duration(seconds: 20));
      }

      return _handleResponse(r);
    } on TimeoutException {
      return {
        'success': false,
        'statusCode': 408,
        'message': 'Koneksi ke server Midtrans timeout. Silakan coba lagi.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.getFriendlyMessage(e),
      };
    }
  }

  /// Mengekstrak snap_token dan redirect_url dari berbagai bentuk payload backend.
  static ({String? snapToken, String? redirectUrl}) extractMidtransCheckout(
    dynamic raw,
  ) {
    if (raw is! Map) return (snapToken: null, redirectUrl: null);

    final candidates = <Map>[
      raw,
      if (raw['data'] is Map) raw['data'] as Map,
      if (raw['payment'] is Map) raw['payment'] as Map,
      if (raw['data'] is Map && raw['data']['payment'] is Map)
        raw['data']['payment'] as Map,
    ];

    String? snapToken;
    String? redirectUrl;

    for (final map in candidates) {
      snapToken ??= _firstNonEmptyString([
        map['snap_token'],
        map['midtrans_snap_token'],
        map['token'],
      ]);
      redirectUrl ??= _firstNonEmptyString([
        map['redirect_url'],
        map['midtrans_redirect_url'],
        map['payment_url'],
        map['checkout_url'],
      ]);
    }

    return (snapToken: snapToken, redirectUrl: redirectUrl);
  }

  static String? _firstNonEmptyString(List<dynamic> values) {
    for (final v in values) {
      final str = v?.toString().trim() ?? '';
      if (str.isNotEmpty && str.toLowerCase() != 'null') {
        return str;
      }
    }
    return null;
  }

  /// Menentukan URL Snap Midtrans final (menggunakan URL sandbox saat mode sandbox).
  static String? resolveMidtransCheckoutUrl({
    String? redirectUrl,
    String? snapToken,
  }) {
    if (redirectUrl != null &&
        redirectUrl.isNotEmpty &&
        (redirectUrl.startsWith('http://') ||
            redirectUrl.startsWith('https://'))) {
      return redirectUrl;
    }
    if (snapToken != null && snapToken.isNotEmpty) {
      return AppConfig.getMidtransSnapUrl(snapToken);
    }
    return null;
  }

  /// Menginisiasi atau menggunakan ulang sesi checkout Midtrans tanpa request ganda.
  Future<
      ({
        String? redirectUrl,
        String? snapToken,
        String? errorMessage,
        int? statusCode,
      })> initiateMidtransPayment({
    required String bookingId,
    Map<String, dynamic>? cachedData,
  }) async {
    final cached = extractMidtransCheckout(cachedData);
    final cachedUrl = resolveMidtransCheckoutUrl(
      redirectUrl: cached.redirectUrl,
      snapToken: cached.snapToken,
    );
    if (cachedUrl != null) {
      return (
        redirectUrl: cachedUrl,
        snapToken: cached.snapToken,
        errorMessage: null,
        statusCode: 200,
      );
    }

    final payResult = await createBookingPayment(
      bookingId: bookingId,
      paymentMethod: 'midtrans',
    );

    if (payResult['success'] == true) {
      final extracted = extractMidtransCheckout(payResult['data']);
      final resolvedUrl = resolveMidtransCheckoutUrl(
        redirectUrl: extracted.redirectUrl,
        snapToken: extracted.snapToken,
      );
      if (resolvedUrl != null) {
        return (
          redirectUrl: resolvedUrl,
          snapToken: extracted.snapToken,
          errorMessage: null,
          statusCode: 200,
        );
      }
      return (
        redirectUrl: null,
        snapToken: null,
        errorMessage: 'Token atau tautan pembayaran tidak diterima dari server.',
        statusCode: 200,
      );
    }

    return (
      redirectUrl: null,
      snapToken: null,
      errorMessage: payResult['message']?.toString(),
      statusCode: payResult['statusCode'] as int?,
    );
  }

  /// Simulasi Pembayaran Sukses untuk Demo / Expo
  /// Memanggil endpoint backend /api/payment/confirm-dummy
  Future<Map<String, dynamic>> confirmPaymentSimulation({
    required String bookingId,
    String method = 'midtrans',
  }) async {
    try {
      final headers = await _authHeaders();
      final body = jsonEncode({
        'booking_id': bookingId,
        'method': method,
        'is_demo': true,
      });

      final r = await http.post(
        Uri.parse('$baseUrl/payment/confirm-dummy'),
        headers: {
          ...headers,
          'X-Demo-Mode': 'true',
        },
        body: body,
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.getFriendlyMessage(
          e,
          fallback: 'Simulasi pembayaran belum dapat diproses. Silakan coba lagi.',
        ),
      };
    }
  }

  // ── REVIEWS ────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getCourseReviews(
    String courseId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/courses/$courseId/reviews',
        ),
        headers: _publicHeaders,
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> createReview({
    required String courseId,
    required int rating,
    required String comment,
  }) async {
    try {
      final r = await http.post(
        Uri.parse(
          '$baseUrl/courses/$courseId/reviews',
        ),
        headers: await _authHeaders(),
        body: jsonEncode({
          'rating': rating,
          'comment': comment,
        }),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── CHATBOT ────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> sendChatbotMessage(
    String message,
  ) async {
    try {
      final r = await http.post(
        Uri.parse(
          '$baseUrl/chatbot/messages',
        ),
        headers: await _authHeaders(),
        body: jsonEncode({
          'message': message,
        }),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getChatbotHistory() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/chatbot/history',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── COURSE SCHEDULES ───────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getCourseSchedules(
    String courseId,
  ) async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/courses/$courseId/schedules',
        ),
        headers: _publicHeaders,
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  // ── SUBSCRIPTION PLANS ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getSubscriptionPlans() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/subscription/plans',
        ),
        headers: _publicHeaders,
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }

  Future<Map<String, dynamic>> getMySubscriptions() async {
    try {
      final r = await http.get(
        Uri.parse(
          '$baseUrl/subscriptions',
        ),
        headers: await _authHeaders(),
      );

      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.networkFriendlyMessage,
      };
    }
  }
  Future<Map<String, dynamic>> getSubscriptionDetail(String id) async {
    try {
      final r = await http.get(
        Uri.parse('$baseUrl/subscriptions/$id'),
        headers: await _authHeaders(),
      );
      return _handleResponse(r);
    } catch (e) {
      return {
        'success': false,
        'message': AppExceptionHandler.getFriendlyMessage(e),
      };
    }
  }

  // ── NOTIFICATIONS ──────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getNotifications() async {
    try {
      final r = await http
          .get(
            Uri.parse('$baseUrl/notifications'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 8));
      return _handleResponse(r);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('getNotifications fallback: $e');
      }
      return {'success': false, 'message': 'Notifikasi server belum tersedia'};
    }
  }
}
