import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/di/injection_container.dart';
import '../models/receipt_data.dart';

enum ThermalPaperWidth {
  mm58,
  mm80,
}

extension ThermalPaperWidthMeta on ThermalPaperWidth {
  String get title => this == ThermalPaperWidth.mm58
      ? 'Kecil (58mm)'
      : 'Besar (80mm)';

  String get subtitle => this == ThermalPaperWidth.mm58
      ? 'Printer Bluetooth Mini / Portable'
      : 'Printer Kasir POS Desktop';

  int get charsPerLine => this == ThermalPaperWidth.mm58 ? 32 : 48;

  PaperSize get escPosPaperSize =>
      this == ThermalPaperWidth.mm58 ? PaperSize.mm58 : PaperSize.mm80;

  double get previewWidth => this == ThermalPaperWidth.mm58 ? 275 : 340;
}

class ThermalPrinterScanResult {
  final bool supported;
  final bool permissionGranted;
  final bool permanentlyDenied;
  final bool bluetoothEnabled;
  final List<BluetoothInfo> devices;
  final String? errorMessage;

  const ThermalPrinterScanResult({
    required this.supported,
    required this.permissionGranted,
    required this.permanentlyDenied,
    required this.bluetoothEnabled,
    required this.devices,
    this.errorMessage,
  });
}

class ThermalPrintResult {
  final bool success;
  final String message;

  const ThermalPrintResult({required this.success, required this.message});
}

/// Manages Bluetooth thermal printer permissions, pairing lookup, connection,
/// saved printer preferences, and ESC/POS byte generation for 58mm & 80mm rolls.
class ThermalPrinterService {
  static const _prefPrinterMacKey = 'skilloka_thermal_printer_mac';
  static const _prefPrinterNameKey = 'skilloka_thermal_printer_name';
  static const _prefPaperWidthKey = 'skilloka_thermal_paper_width';

  static ThermalPrinterService? _instance;
  factory ThermalPrinterService() => _instance ??= ThermalPrinterService._();
  ThermalPrinterService._();

  String? _connectedMac;
  String? _connectedName;

  String? get connectedMac => _connectedMac;
  String? get connectedName => _connectedName;

  SharedPreferences? get _prefs {
    try {
      if (sl.isRegistered<SharedPreferences>()) {
        return sl<SharedPreferences>();
      }
    } catch (_) {}
    return null;
  }

  String? get savedPrinterMac => _prefs?.getString(_prefPrinterMacKey);
  String? get savedPrinterName => _prefs?.getString(_prefPrinterNameKey);

  ThermalPaperWidth get savedPaperWidth {
    final raw = _prefs?.getString(_prefPaperWidthKey);
    return raw == 'mm80' ? ThermalPaperWidth.mm80 : ThermalPaperWidth.mm58;
  }

  Future<void> savePaperWidth(ThermalPaperWidth width) async {
    await _prefs?.setString(
      _prefPaperWidthKey,
      width == ThermalPaperWidth.mm80 ? 'mm80' : 'mm58',
    );
  }

  Future<void> _savePrinter(String mac, String name) async {
    await _prefs?.setString(_prefPrinterMacKey, mac);
    await _prefs?.setString(_prefPrinterNameKey, name);
  }

  bool get isPlatformSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Requests Bluetooth runtime permissions BEFORE calling any plugin method
  /// (prevents PrintBluetoothThermal Android 12+ silent hang when ungranted).
  Future<({bool granted, bool permanentlyDenied})> ensureBluetoothPermissions() async {
    if (!isPlatformSupported) {
      return (granted: false, permanentlyDenied: false);
    }

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final statuses = await [
          Permission.bluetoothConnect,
          Permission.bluetoothScan,
        ].request().timeout(
          const Duration(seconds: 8),
          onTimeout: () => <Permission, PermissionStatus>{},
        );

        final connectStatus = statuses[Permission.bluetoothConnect];
        final scanStatus = statuses[Permission.bluetoothScan];
        final permGrantedByPlugin = await PrintBluetoothThermal
            .isPermissionBluetoothGranted
            .timeout(const Duration(seconds: 4), onTimeout: () => false);

        final granted = permGrantedByPlugin ||
            (connectStatus != null && connectStatus.isGranted);
        final permanentlyDenied = !granted &&
            ((connectStatus?.isPermanentlyDenied ?? false) ||
                (scanStatus?.isPermanentlyDenied ?? false));

        return (granted: granted, permanentlyDenied: permanentlyDenied);
      }

      // iOS Bluetooth permission
      final btStatus = await Permission.bluetooth.request().timeout(
        const Duration(seconds: 8),
        onTimeout: () => PermissionStatus.denied,
      );
      final pluginGranted = await PrintBluetoothThermal
          .isPermissionBluetoothGranted
          .timeout(const Duration(seconds: 4), onTimeout: () => btStatus.isGranted);
      return (
        granted: pluginGranted || btStatus.isGranted,
        permanentlyDenied: btStatus.isPermanentlyDenied,
      );
    } catch (_) {
      return (granted: false, permanentlyDenied: false);
    }
  }

  Future<ThermalPrinterScanResult> loadPairedPrinters() async {
    if (!isPlatformSupported) {
      return const ThermalPrinterScanResult(
        supported: false,
        permissionGranted: false,
        permanentlyDenied: false,
        bluetoothEnabled: false,
        devices: [],
        errorMessage:
            'Koneksi Bluetooth printer langsung hanya tersedia di Android/iOS. '
            'Gunakan Cetak Sistem / PDF.',
      );
    }

    final perm = await ensureBluetoothPermissions();
    if (!perm.granted) {
      return ThermalPrinterScanResult(
        supported: true,
        permissionGranted: false,
        permanentlyDenied: perm.permanentlyDenied,
        bluetoothEnabled: false,
        devices: const [],
        errorMessage: 'Izin Bluetooth diperlukan untuk mendeteksi printer thermal.',
      );
    }

    try {
      final enabled = await PrintBluetoothThermal.bluetoothEnabled
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (!enabled) {
        return const ThermalPrinterScanResult(
          supported: true,
          permissionGranted: true,
          permanentlyDenied: false,
          bluetoothEnabled: false,
          devices: [],
          errorMessage: 'Bluetooth HP belum aktif. Silakan nyalakan Bluetooth terlebih dahulu.',
        );
      }

      final devices = await PrintBluetoothThermal.pairedBluetooths
          .timeout(const Duration(seconds: 6), onTimeout: () => <BluetoothInfo>[]);

      return ThermalPrinterScanResult(
        supported: true,
        permissionGranted: true,
        permanentlyDenied: false,
        bluetoothEnabled: true,
        devices: devices,
      );
    } catch (_) {
      return const ThermalPrinterScanResult(
        supported: true,
        permissionGranted: true,
        permanentlyDenied: false,
        bluetoothEnabled: true,
        devices: [],
        errorMessage: 'Tidak dapat membaca daftar perangkat Bluetooth. Pastikan Bluetooth aktif lalu coba lagi.',
      );
    }
  }

  Future<bool> checkConnectionStatus() async {
    if (!isPlatformSupported) return false;
    try {
      final perm = await PrintBluetoothThermal.isPermissionBluetoothGranted
          .timeout(const Duration(seconds: 3), onTimeout: () => false);
      if (!perm) return false;

      final connected = await PrintBluetoothThermal.connectionStatus
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (!connected) {
        _connectedMac = null;
        _connectedName = null;
      }
      return connected;
    } catch (_) {
      _connectedMac = null;
      _connectedName = null;
      return false;
    }
  }

  Future<ThermalPrintResult> connect(BluetoothInfo device) async {
    if (!isPlatformSupported) {
      return const ThermalPrintResult(
        success: false,
        message: 'Bluetooth printer hanya didukung di perangkat Android/iOS.',
      );
    }

    final perm = await ensureBluetoothPermissions();
    if (!perm.granted) {
      return const ThermalPrintResult(
        success: false,
        message: 'Izin Bluetooth belum diberikan.',
      );
    }

    try {
      final enabled = await PrintBluetoothThermal.bluetoothEnabled
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (!enabled) {
        return const ThermalPrintResult(
          success: false,
          message: 'Bluetooth mati. Nyalakan Bluetooth di HP Anda.',
        );
      }

      // Always disconnect previous socket before reconnecting (guards native
      // plugin state bug when outputStream != null).
      await PrintBluetoothThermal.disconnect
          .timeout(const Duration(seconds: 3), onTimeout: () => false);

      final connected = await PrintBluetoothThermal.connect(
        macPrinterAddress: device.macAdress,
      ).timeout(const Duration(seconds: 12), onTimeout: () => false);

      if (connected) {
        final displayName = device.name.trim().isEmpty || device.name == 'null'
            ? 'Printer Thermal'
            : device.name.trim();
        _connectedMac = device.macAdress;
        _connectedName = displayName;
        await _savePrinter(device.macAdress, displayName);
        return ThermalPrintResult(
          success: true,
          message: 'Terhubung ke $displayName',
        );
      }

      _connectedMac = null;
      _connectedName = null;
      return const ThermalPrintResult(
        success: false,
        message:
            'Gagal terhubung ke printer. Pastikan printer thermal menyala dan dalam jangkauan.',
      );
    } catch (e) {
      _connectedMac = null;
      _connectedName = null;
      return ThermalPrintResult(
        success: false,
        message: 'Kesalahan koneksi printer: $e',
      );
    }
  }

  Future<void> disconnect() async {
    if (!isPlatformSupported) return;
    try {
      await PrintBluetoothThermal.disconnect
          .timeout(const Duration(seconds: 3), onTimeout: () => false);
    } finally {
      _connectedMac = null;
      _connectedName = null;
    }
  }

  Future<ThermalPrintResult> printReceipt(
    ReceiptData receipt,
    ThermalPaperWidth width, {
    BluetoothInfo? targetDevice,
  }) async {
    if (!isPlatformSupported) {
      return const ThermalPrintResult(
        success: false,
        message: 'Gunakan Cetak Sistem / PDF pada platform non-mobile.',
      );
    }

    final connected = await _ensureConnectedForPrint(targetDevice);
    if (!connected.success) return connected;

    try {
      await savePaperWidth(width);
      final bytes = await buildReceiptBytes(receipt, width);
      final ok = await PrintBluetoothThermal.writeBytes(bytes)
          .timeout(const Duration(seconds: 15), onTimeout: () => false);

      if (ok) {
        return ThermalPrintResult(
          success: true,
          message: 'Struk berhasil dicetak (${width.title}).',
        );
      }
      _connectedMac = null;
      _connectedName = null;
      return const ThermalPrintResult(
        success: false,
        message: 'Printer terputus saat mengirim data. Silakan hubungkan ulang.',
      );
    } catch (_) {
      return const ThermalPrintResult(
        success: false,
        message: 'Proses cetak belum berhasil. Pastikan printer terhubung dan coba lagi.',
      );
    }
  }

  Future<ThermalPrintResult> printTestPage(
    ThermalPaperWidth width, {
    BluetoothInfo? targetDevice,
  }) async {
    if (!isPlatformSupported) {
      return const ThermalPrintResult(
        success: false,
        message: 'Bluetooth printer tidak didukung di platform ini.',
      );
    }

    final connected = await _ensureConnectedForPrint(targetDevice);
    if (!connected.success) return connected;

    try {
      await savePaperWidth(width);
      final bytes = await buildTestBytes(width);
      final ok = await PrintBluetoothThermal.writeBytes(bytes)
          .timeout(const Duration(seconds: 10), onTimeout: () => false);
      return ThermalPrintResult(
        success: ok,
        message: ok
            ? 'Tes cetak (${width.title}) berhasil dikirim ke printer.'
            : 'Gagal mengirim tes cetak ke printer.',
      );
    } catch (_) {
      return const ThermalPrintResult(
        success: false,
        message: 'Tes cetak belum berhasil. Periksa koneksi printer lalu coba lagi.',
      );
    }
  }

  Future<ThermalPrintResult> _ensureConnectedForPrint(
    BluetoothInfo? targetDevice,
  ) async {
    final perm = await ensureBluetoothPermissions();
    if (!perm.granted) {
      return const ThermalPrintResult(
        success: false,
        message: 'Izin Bluetooth belum diaktifkan.',
      );
    }

    if (targetDevice != null && targetDevice.macAdress != _connectedMac) {
      return connect(targetDevice);
    }

    final isStillConnected = await checkConnectionStatus();
    if (isStillConnected) {
      return const ThermalPrintResult(success: true, message: 'Terhubung');
    }

    // Attempt auto-reconnect using targetDevice or last saved printer MAC
    final mac = targetDevice?.macAdress ?? savedPrinterMac;
    final name = targetDevice?.name ?? savedPrinterName ?? 'Printer Thermal';
    if (mac != null && mac.isNotEmpty) {
      return connect(BluetoothInfo(name: name, macAdress: mac));
    }

    return const ThermalPrintResult(
      success: false,
      message: 'Belum ada printer thermal yang dipilih.',
    );
  }

  /// Pure ESC/POS byte builder for both 58mm (32 cols) and 80mm (48 cols).
  Future<List<int>> buildReceiptBytes(
    ReceiptData receipt,
    ThermalPaperWidth width, {
    CapabilityProfile? profileOverride,
  }) async {
    final profile = profileOverride ?? await CapabilityProfile.load();
    final generator = Generator(width.escPosPaperSize, profile);
    final cols = width.charsPerLine;

    String safe(String raw) => ReceiptData.toSafeLatinText(raw).trim();
    final List<int> bytes = [];

    bytes.addAll(generator.reset());

    // Header
    bytes.addAll(
      generator.text(
        'SKILLOKA INDONESIA',
        styles: PosStyles(
          align: PosAlign.center,
          bold: true,
          height: width == ThermalPaperWidth.mm80
              ? PosTextSize.size2
              : PosTextSize.size1,
          width: width == ThermalPaperWidth.mm80
              ? PosTextSize.size2
              : PosTextSize.size1,
        ),
      ),
    );
    bytes.addAll(
      generator.text(
        'Pusat Pelatihan Vokasi Indramayu',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(
      generator.text(
        'Website: skilloka.my.id',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.hr(len: cols));

    // Transaction Metadata
    bytes.addAll(
      _keyValueLines(
        generator,
        'NO BUKTI',
        '#${safe(receipt.bookingCode).toUpperCase()}',
        cols,
      ),
    );
    bytes.addAll(_keyValueLines(generator, 'TANGGAL', safe(receipt.paidAt), cols));
    bytes.addAll(_keyValueLines(generator, 'KASIR', 'ONLINE/MIDTRANS', cols));
    bytes.addAll(
      _keyValueLines(generator, 'SISWA', safe(receipt.userName).toUpperCase(), cols),
    );
    bytes.addAll(_keyValueLines(generator, 'NO HP', safe(receipt.userPhone), cols));
    bytes.addAll(generator.hr(len: cols));

    // Item Details
    for (final line in _wrapText(safe(receipt.courseTitle), cols)) {
      bytes.addAll(generator.text(line, styles: const PosStyles(bold: true)));
    }
    for (final line in _wrapText('Mitra: ${safe(receipt.lpkName)}', cols)) {
      bytes.addAll(generator.text(line));
    }
    bytes.addAll(
      _keyValueLines(
        generator,
        '1x Kursus',
        ReceiptData.formatRupiah(receipt.coursePrice),
        cols,
      ),
    );
    if (receipt.subscriptionFee > 0) {
      bytes.addAll(
        _keyValueLines(
          generator,
          'Langganan',
          ReceiptData.formatRupiah(receipt.subscriptionFee),
          cols,
        ),
      );
    }
    bytes.addAll(
      _keyValueLines(
        generator,
        'Biaya Admin',
        ReceiptData.formatRupiah(receipt.adminFee),
        cols,
      ),
    );
    bytes.addAll(generator.hr(len: cols));

    // Total & Payment Method
    bytes.addAll(
      _keyValueLines(
        generator,
        'TOTAL BAYAR',
        ReceiptData.formatRupiah(receipt.totalAmount),
        cols,
        bold: true,
      ),
    );
    bytes.addAll(
      _keyValueLines(generator, 'METODE', safe(receipt.paymentMethod), cols),
    );
    bytes.addAll(generator.feed(1));

    // Paid Stamp
    bytes.addAll(
      generator.text(
        '*** L U N A S ***',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );
    bytes.addAll(generator.feed(1));

    // QR Code Verification
    bytes.addAll(
      generator.qrcode(
        safe(receipt.posQrPayload),
        align: PosAlign.center,
        size: width == ThermalPaperWidth.mm80 ? QRSize.size6 : QRSize.size4,
        cor: QRCorrection.M,
      ),
    );
    bytes.addAll(
      generator.text(
        'REF: ${safe(receipt.bookingCode)}',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );
    bytes.addAll(generator.hr(len: cols));

    // Footer
    bytes.addAll(
      generator.text(
        'Simpan struk sebagai bukti sah.',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(
      generator.text(
        'Tunjukkan ke admin LPK saat hadir.',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(
      generator.text(
        'CS: 0812-3456-7890',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );

    bytes.addAll(generator.feed(2));
    bytes.addAll(generator.cut());

    return bytes;
  }

  Future<List<int>> buildTestBytes(
    ThermalPaperWidth width, {
    CapabilityProfile? profileOverride,
  }) async {
    final profile = profileOverride ?? await CapabilityProfile.load();
    final generator = Generator(width.escPosPaperSize, profile);
    final cols = width.charsPerLine;
    final List<int> bytes = [];

    bytes.addAll(generator.reset());
    bytes.addAll(
      generator.text(
        'SKILLOKA TEST PRINT',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );
    bytes.addAll(
      generator.text(
        'Ukuran Kertas: ${ReceiptData.toSafeLatinText(width.title)}',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.hr(len: cols));
    bytes.addAll(
      generator.text(
        'Koneksi Printer Thermal OK!',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );
    bytes.addAll(generator.feed(2));
    bytes.addAll(generator.cut());

    return bytes;
  }

  /// Renders left/right key-value lines using monospace spacing so both
  /// entry-level 58mm and enterprise 80mm ESC/POS printers align cleanly.
  List<int> _keyValueLines(
    Generator generator,
    String left,
    String right,
    int maxWidth, {
    bool bold = false,
  }) {
    final style = PosStyles(bold: bold);
    final cleanLeft = left.trim();
    final cleanRight = right.trim();

    if (cleanLeft.length + 1 + cleanRight.length <= maxWidth) {
      final spaces = maxWidth - cleanLeft.length - cleanRight.length;
      return generator.text('$cleanLeft${' ' * spaces}$cleanRight', styles: style);
    }

    final List<int> bytes = [];
    final wrappedLeft = _wrapText(cleanLeft, maxWidth);
    for (int i = 0; i < wrappedLeft.length - 1; i++) {
      bytes.addAll(generator.text(wrappedLeft[i], styles: style));
    }
    final lastLeft = wrappedLeft.last;
    if (lastLeft.length + 1 + cleanRight.length <= maxWidth) {
      final spaces = maxWidth - lastLeft.length - cleanRight.length;
      bytes.addAll(
        generator.text('$lastLeft${' ' * spaces}$cleanRight', styles: style),
      );
    } else {
      bytes.addAll(generator.text(lastLeft, styles: style));
      bytes.addAll(
        generator.text(
          cleanRight,
          styles: PosStyles(align: PosAlign.right, bold: bold),
        ),
      );
    }
    return bytes;
  }

  List<String> _wrapText(String text, int maxWidth) {
    if (text.isEmpty) return [''];
    if (text.length <= maxWidth) return [text];

    final lines = <String>[];
    final words = text.split(RegExp(r'\s+'));
    var current = '';

    for (final word in words) {
      if (word.length > maxWidth) {
        if (current.isNotEmpty) {
          lines.add(current);
          current = '';
        }
        for (var i = 0; i < word.length; i += maxWidth) {
          final end = (i + maxWidth < word.length) ? i + maxWidth : word.length;
          lines.add(word.substring(i, end));
        }
        continue;
      }

      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= maxWidth) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
      }
    }
    if (current.isNotEmpty) {
      lines.add(current);
    }
    return lines;
  }
}
