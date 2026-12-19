import 'dart:async';
import 'dart:io';

/// Exception classes for error handling
class ServerException implements Exception {
  final String message;
  final int? statusCode;
  final dynamic data;

  const ServerException({required this.message, this.statusCode, this.data});

  @override
  String toString() => 'ServerException: $message (status: $statusCode)';
}

class CacheException implements Exception {
  final String message;

  const CacheException({required this.message});

  @override
  String toString() => 'CacheException: $message';
}

class NetworkException implements Exception {
  final String message;

  const NetworkException({this.message = 'No internet connection'});

  @override
  String toString() => 'NetworkException: $message';
}

class AuthException implements Exception {
  final String message;
  final AuthExceptionType type;

  const AuthException({
    required this.message,
    this.type = AuthExceptionType.unknown,
  });

  @override
  String toString() => 'AuthException: $message (type: $type)';
}

enum AuthExceptionType {
  invalidCredentials,
  tokenExpired,
  unauthorized,
  accountLocked,
  unknown,
}

class ValidationException implements Exception {
  final String message;
  final Map<String, List<String>>? errors;

  const ValidationException({required this.message, this.errors});

  @override
  String toString() => 'ValidationException: $message';
}

class SecurityException implements Exception {
  final String message;
  final SecurityExceptionType type;

  const SecurityException({
    required this.message,
    this.type = SecurityExceptionType.unknown,
  });

  @override
  String toString() => 'SecurityException: $message (type: $type)';
}

enum SecurityExceptionType {
  rootedDevice,
  jailbrokenDevice,
  sslPinningFailed,
  unknown,
}

class LocationException implements Exception {
  final String message;
  final LocationExceptionType type;

  const LocationException({
    required this.message,
    this.type = LocationExceptionType.unknown,
  });

  @override
  String toString() => 'LocationException: $message (type: $type)';
}

enum LocationExceptionType {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  timeout,
  unknown,
}

/// Helper untuk menghasilkan pesan error yang ramah, sopan, dan mudah dipahami pengguna.
class AppExceptionHandler {
  static const String defaultFriendlyMessage =
      'Terjadi kendala sementara. Silakan coba beberapa saat lagi.';
  static const String networkFriendlyMessage =
      'Tidak dapat terhubung ke internet. Periksa koneksi data atau Wi-Fi Anda lalu coba lagi.';
  static const String serverFriendlyMessage =
      'Layanan sedang sibuk atau dalam pemeliharaan. Silakan coba beberapa saat lagi.';
  static const String rateLimitFriendlyMessage =
      'Terlalu banyak permintaan dalam waktu singkat. Mohon tunggu sebentar lalu coba lagi.';

  /// Mengonversi status HTTP dan pesan mentah dari server menjadi pesan ramah pengguna.
  static String friendlyHttpMessage(
    int? statusCode, {
    String? rawMessage,
    String fallback = defaultFriendlyMessage,
  }) {
    final raw = (rawMessage ?? '').trim();
    final lower = raw.toLowerCase();

    if (statusCode == 401) {
      return 'Sesi login Anda telah berakhir. Silakan masuk kembali.';
    }
    if (statusCode == 403) {
      return 'Anda tidak memiliki akses untuk melakukan tindakan ini.';
    }
    if (statusCode == 404) {
      return 'Data yang Anda cari tidak ditemukan.';
    }
    if (statusCode == 408) {
      return 'Waktu koneksi habis. Pastikan jaringan Anda stabil lalu coba lagi.';
    }
    if (statusCode == 429 || lower.contains('too many attempts')) {
      return rateLimitFriendlyMessage;
    }
    if (statusCode != null && statusCode >= 500) {
      return serverFriendlyMessage;
    }

    if (raw.isEmpty || _looksTechnical(raw)) {
      return fallback;
    }
    return raw;
  }

  /// Mendeteksi string teknis yang tidak seharusnya tampil ke pengguna.
  static bool _looksTechnical(String text) {
    final lower = text.toLowerCase();
    return lower == 'server error' ||
        lower.startsWith('error ') ||
        lower.contains('exception') ||
        lower.contains('sqlstate') ||
        lower.contains('stack trace') ||
        lower.contains('socket') ||
        lower.contains('connection refused') ||
        lower.contains('failed host lookup') ||
        lower.contains('errno') ||
        lower.contains('status:') ||
        lower.contains('(500)') ||
        lower.contains('(429)') ||
        lower.contains('curl ');
  }

  static String getFriendlyMessage(
    dynamic error, {
    String fallback = defaultFriendlyMessage,
  }) {
    if (error is LocationException) {
      return _looksTechnical(error.message)
          ? 'Gagal mendeteksi lokasi GPS saat ini. Pastikan GPS aktif dan coba lagi.'
          : error.message;
    }
    if (error is NetworkException ||
        error is SocketException ||
        error is TimeoutException) {
      return networkFriendlyMessage;
    }
    if (error is FormatException) {
      return 'Data dari server belum dapat diproses saat ini. Silakan coba lagi.';
    }
    if (error is ServerException) {
      return friendlyHttpMessage(
        error.statusCode,
        rawMessage: error.message,
        fallback: serverFriendlyMessage,
      );
    }
    if (error is AuthException) {
      if (error.type == AuthExceptionType.tokenExpired) {
        return 'Sesi login telah berakhir. Silakan masuk kembali.';
      }
      if (error.type == AuthExceptionType.unauthorized) {
        return 'Akses ditolak. Anda tidak memiliki izin untuk tindakan ini.';
      }
      return _looksTechnical(error.message) ? fallback : error.message;
    }
    if (error is ValidationException) {
      return _looksTechnical(error.message)
          ? 'Data yang dimasukkan belum sesuai. Mohon periksa kembali.'
          : error.message;
    }

    final raw = (error?.toString() ?? '').replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    if (raw.isEmpty) return fallback;

    final lower = raw.toLowerCase();
    if (lower.contains('too many attempts') || lower.contains('429')) {
      return rateLimitFriendlyMessage;
    }
    if (lower.contains('socket') ||
        lower.contains('connection') ||
        lower.contains('network') ||
        lower.contains('timeout') ||
        lower.contains('host lookup')) {
      return networkFriendlyMessage;
    }
    if (_looksTechnical(raw)) {
      return fallback;
    }
    return raw;
  }
}
