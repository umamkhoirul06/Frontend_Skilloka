import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/security/secure_storage.dart';

class AuthRepository {
  final ApiClient apiClient;
  final SecureStorageService secureStorage;

  AuthRepository({required this.apiClient, required this.secureStorage});

  // 🛠️ FUNGSI PENYELAMAT: Mengubah String paksa menjadi JSON Map
  // 🛠️ FUNGSI PENYELAMAT & DETEKTIF
  Map<String, dynamic> _parseData(dynamic responseData) {
    if (responseData is String) {
      try {
        return jsonDecode(responseData);
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Server response parse error: $e');
        }
        throw Exception(
            'Layanan sedang mengalami gangguan sementara. Silakan coba beberapa saat lagi.');
      }
    }
    return responseData as Map<String, dynamic>;
  }

  // 1. Fungsi Tembak API Minta OTP
  Future<bool> sendOtp(String phone) async {
    try {
      final response = await apiClient.post(
        '/auth/send-otp',
        data: {'phone': phone},
      );

      // Gunakan fungsi penyelamat di sini
      final data = _parseData(response.data);
      return data['status'] == 'success';
    } catch (e) {
      throw Exception(
        AppExceptionHandler.getFriendlyMessage(
          e,
          fallback: 'Kode OTP belum dapat dikirim saat ini. Silakan coba lagi.',
        ),
      );
    }
  }

  // 2. Fungsi Tembak API Verifikasi OTP & Simpan Token
  Future<bool> verifyOtp(String phone, String otp) async {
    try {
      final response = await apiClient.post(
        '/auth/verify-otp',
        data: {
          'phone': phone,
          'otp': otp,
        },
      );

      // Gunakan fungsi penyelamat di sini
      final data = _parseData(response.data);

      if (data['status'] == 'success') {
        // Ambil token dari JSON response
        final accessToken = data['data']['access_token'];
        final refreshToken = data['data']['refresh_token'];

        // Simpan token ke HP user secara aman
        await secureStorage.saveAccessToken(accessToken);
        await secureStorage.saveRefreshToken(refreshToken);

        return true;
      }
      return false;
    } catch (e) {
      throw Exception(
        AppExceptionHandler.getFriendlyMessage(
          e,
          fallback: 'Kode OTP belum sesuai atau gagal diverifikasi. Silakan coba lagi.',
        ),
      );
    }
  }
}
