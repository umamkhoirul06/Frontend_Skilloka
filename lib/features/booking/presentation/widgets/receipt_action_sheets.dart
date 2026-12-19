import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/receipt_data.dart';
import '../../data/services/receipt_pdf_service.dart';
import '../../data/services/thermal_printer_service.dart';

/// Opens the mobile print sheet supporting direct Bluetooth thermal printers
/// (58mm small & 80mm large) as well as system/PDF printing (58mm, 80mm, A4).
Future<void> showThermalPrintSheet({
  required BuildContext context,
  required ReceiptData receipt,
  required ThermalPaperWidth initialPaperWidth,
  required int activeTabIndex,
  ValueChanged<ThermalPaperWidth>? onPaperWidthChanged,
  VoidCallback? onConnectionChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ThermalPrintSheet(
      receipt: receipt,
      initialPaperWidth: initialPaperWidth,
      activeTabIndex: activeTabIndex,
      onPaperWidthChanged: onPaperWidthChanged,
      onConnectionChanged: onConnectionChanged,
    ),
  );
}

/// Opens the mobile share/export sheet supporting real PDF export (58mm, 80mm,
/// and A4) to WhatsApp / other apps, PDF save/preview, and plain text sharing.
Future<void> showShareReceiptSheet({
  required BuildContext context,
  required ReceiptData receipt,
  required ReceiptPdfFormat initialFormat,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ShareReceiptSheet(
      receipt: receipt,
      initialFormat: initialFormat,
    ),
  );
}

class _ThermalPrintSheet extends StatefulWidget {
  final ReceiptData receipt;
  final ThermalPaperWidth initialPaperWidth;
  final int activeTabIndex;
  final ValueChanged<ThermalPaperWidth>? onPaperWidthChanged;
  final VoidCallback? onConnectionChanged;

  const _ThermalPrintSheet({
    required this.receipt,
    required this.initialPaperWidth,
    required this.activeTabIndex,
    this.onPaperWidthChanged,
    this.onConnectionChanged,
  });

  @override
  State<_ThermalPrintSheet> createState() => _ThermalPrintSheetState();
}

class _ThermalPrintSheetState extends State<_ThermalPrintSheet> {
  final _thermalService = ThermalPrinterService();
  final _pdfService = const ReceiptPdfService();

  late ThermalPaperWidth _paperWidth;
  ThermalPrinterScanResult? _scanResult;
  BluetoothInfo? _selectedDevice;
  bool _isScanning = true;
  bool _isConnected = false;
  bool _isBusy = false;
  String? _statusBanner;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _paperWidth = widget.initialPaperWidth;
    _initBluetoothState();
  }

  Future<void> _initBluetoothState() async {
    setState(() {
      _isScanning = true;
      _statusBanner = null;
    });

    final scan = await _thermalService.loadPairedPrinters();
    bool connected = false;
    if (scan.supported && scan.permissionGranted && scan.bluetoothEnabled) {
      connected = await _thermalService.checkConnectionStatus();
    }

    if (!mounted) return;

    BluetoothInfo? initialSelected;
    final activeMac = _thermalService.connectedMac ?? _thermalService.savedPrinterMac;
    if (activeMac != null) {
      for (final d in scan.devices) {
        if (d.macAdress == activeMac) {
          initialSelected = d;
          break;
        }
      }
    }
    initialSelected ??= scan.devices.isNotEmpty ? scan.devices.first : null;

    setState(() {
      _scanResult = scan;
      _isConnected = connected;
      _selectedDevice = initialSelected;
      _isScanning = false;
    });
  }

  Future<void> _connectSelected(BluetoothInfo device) async {
    setState(() {
      _isBusy = true;
      _selectedDevice = device;
      _statusBanner = null;
    });

    final res = await _thermalService.connect(device);
    if (!mounted) return;

    setState(() {
      _isBusy = false;
      _isConnected = res.success;
      _statusBanner = res.message;
      _statusIsError = !res.success;
    });
    widget.onConnectionChanged?.call();
  }

  Future<void> _disconnectPrinter() async {
    setState(() => _isBusy = true);
    await _thermalService.disconnect();
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _isConnected = false;
      _statusBanner = 'Koneksi printer diputus.';
      _statusIsError = false;
    });
    widget.onConnectionChanged?.call();
  }

  Future<void> _printDirectThermal() async {
    setState(() {
      _isBusy = true;
      _statusBanner = null;
    });

    final res = await _thermalService.printReceipt(
      widget.receipt,
      _paperWidth,
      targetDevice: _selectedDevice,
    );
    if (!mounted) return;

    final connectedNow = await _thermalService.checkConnectionStatus();
    if (!mounted) return;

    setState(() {
      _isBusy = false;
      _isConnected = connectedNow;
      _statusBanner = res.message;
      _statusIsError = !res.success;
    });
    widget.onConnectionChanged?.call();

    if (res.success) {
      HapticFeedback.mediumImpact();
    }
  }

  Future<void> _printTest() async {
    setState(() {
      _isBusy = true;
      _statusBanner = null;
    });

    final res = await _thermalService.printTestPage(
      _paperWidth,
      targetDevice: _selectedDevice,
    );
    if (!mounted) return;

    final connectedNow = await _thermalService.checkConnectionStatus();
    if (!mounted) return;

    setState(() {
      _isBusy = false;
      _isConnected = connectedNow;
      _statusBanner = res.message;
      _statusIsError = !res.success;
    });
    widget.onConnectionChanged?.call();
  }

  Future<void> _printViaSystem(ReceiptPdfFormat format) async {
    setState(() {
      _isBusy = true;
      _statusBanner = null;
    });

    try {
      await _pdfService.printViaSystemDialog(widget.receipt, format);
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusBanner = 'Dialog cetak PDF belum dapat dibuka. Silakan coba lagi.';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _selectPaperWidth(ThermalPaperWidth width) {
    setState(() => _paperWidth = width);
    _thermalService.savePaperWidth(width);
    widget.onPaperWidthChanged?.call(width);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scan = _scanResult;
    final savedMac = _thermalService.savedPrinterMac;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.print_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cetak Struk Pesanan',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Text(
                        'Printer Thermal Bluetooth (58mm / 80mm) & PDF',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondaryFor(context),
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Muat Ulang Printer',
                  onPressed: _isScanning || _isBusy ? null : _initBluetoothState,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (_statusBanner != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? AppColors.errorContainer
                      : AppColors.successContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _statusIsError
                        ? AppColors.error.withValues(alpha: 0.4)
                        : AppColors.verifiedBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _statusIsError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_rounded,
                      size: 18,
                      color: _statusIsError ? AppColors.error : AppColors.success,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusBanner!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _statusIsError
                              ? const Color(0xFF991B1B)
                              : const Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // 1. Paper width selector (58mm vs 80mm)
            Text(
              '1. Pilih Ukuran Kertas Mesin Thermal',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _PaperSizeOptionCard(
                    title: 'Kecil (58mm)',
                    subtitle: 'Mini Bluetooth / 32 kol',
                    icon: Icons.receipt_rounded,
                    selected: _paperWidth == ThermalPaperWidth.mm58,
                    onTap: () => _selectPaperWidth(ThermalPaperWidth.mm58),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PaperSizeOptionCard(
                    title: 'Besar (80mm)',
                    subtitle: 'Kasir POS / 48 kol',
                    icon: Icons.receipt_long_rounded,
                    selected: _paperWidth == ThermalPaperWidth.mm80,
                    onTap: () => _selectPaperWidth(ThermalPaperWidth.mm80),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // 2. Direct Bluetooth Thermal Printer Section
            Text(
              '2. Printer Thermal Bluetooth',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),

            if (_isScanning)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Mencari printer Bluetooth terpasang...',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              )
            else if (scan != null && !scan.supported)
              _InfoHintCard(
                icon: Icons.info_outline_rounded,
                message: scan.errorMessage ??
                    'Bluetooth printer hanya tersedia di Android/iOS.',
              )
            else if (scan != null && !scan.permissionGranted)
              _InfoHintCard(
                icon: Icons.bluetooth_disabled_rounded,
                message: scan.errorMessage ??
                    'Izin Bluetooth diperlukan untuk mencari printer thermal.',
                actionLabel: scan.permanentlyDenied
                    ? 'Buka Pengaturan HP'
                    : 'Izinkan Bluetooth',
                onAction: () async {
                  if (scan.permanentlyDenied) {
                    await openAppSettings();
                  } else {
                    await _initBluetoothState();
                  }
                },
              )
            else if (scan != null && !scan.bluetoothEnabled)
              _InfoHintCard(
                icon: Icons.bluetooth_rounded,
                message: scan.errorMessage ??
                    'Bluetooth HP belum aktif. Nyalakan Bluetooth di HP lalu tekan Cek Ulang.',
                actionLabel: 'Cek Ulang',
                onAction: _initBluetoothState,
              )
            else if (scan != null && scan.devices.isEmpty)
              _InfoHintCard(
                icon: Icons.print_disabled_rounded,
                message:
                    'Belum ada printer yang ter-pair di HP.\n'
                    'Langkah: Nyalakan printer thermal -> Buka Pengaturan Bluetooth HP -> '
                    'Pair printer (PIN default 0000 / 1234) -> Tekan Muat Ulang.',
                actionLabel: 'Muat Ulang',
                onAction: _initBluetoothState,
              )
            else if (scan != null) ...[
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.outline),
                ),
                child: Column(
                  children: List.generate(scan.devices.length, (i) {
                    final device = scan.devices[i];
                    final isCurrentConnected =
                        _isConnected && _thermalService.connectedMac == device.macAdress;
                    final isSelected = _selectedDevice?.macAdress == device.macAdress;
                    final isSaved = savedMac == device.macAdress;
                    final name = device.name.trim().isEmpty || device.name == 'null'
                        ? 'Printer Bluetooth'
                        : device.name.trim();

                    return Column(
                      children: [
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          dense: true,
                          onTap: _isBusy
                              ? null
                              : () => setState(() => _selectedDevice = device),
                          leading: Icon(
                            isCurrentConnected
                                ? Icons.bluetooth_connected_rounded
                                : Icons.print_rounded,
                            color: isCurrentConnected
                                ? AppColors.success
                                : (isSelected
                                    ? AppColors.primary
                                    : AppColors.textSecondaryFor(context)),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (isCurrentConnected) ...[
                                const SizedBox(width: 6),
                                _MiniBadge(
                                  label: 'Terhubung',
                                  bg: AppColors.successContainer,
                                  fg: AppColors.success,
                                ),
                              ] else if (isSaved) ...[
                                const SizedBox(width: 6),
                                _MiniBadge(
                                  label: 'Terakhir',
                                  bg: AppColors.primaryContainer,
                                  fg: AppColors.primary,
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            device.macAdress,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                            ),
                          ),
                          trailing: isCurrentConnected
                              ? TextButton(
                                  onPressed: _isBusy ? null : _disconnectPrinter,
                                  child: const Text('Putus'),
                                )
                              : OutlinedButton(
                                  onPressed:
                                      _isBusy ? null : () => _connectSelected(device),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 34),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                  ),
                                  child: const Text(
                                    'Hubungkan',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed:
                        _isBusy || _selectedDevice == null ? null : _printTest,
                    icon: const Icon(Icons.bolt_rounded, size: 17),
                    label: const Text('Tes Cetak'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isBusy || _selectedDevice == null
                          ? null
                          : _printDirectThermal,
                      icon: _isBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_rounded, size: 18),
                      label: Text(
                        _isBusy
                            ? 'Mencetak...'
                            : 'Cetak Thermal ${_paperWidth == ThermalPaperWidth.mm58 ? '58mm' : '80mm'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 14),

            // 3. System Print / USB / WiFi / PDF Dialog
            Text(
              '3. Cetak via Layanan Sistem HP / USB / WiFi / PDF',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Gunakan opsi ini untuk printer USB OTG, WiFi, printer kantor A4, '
              'atau aplikasi driver thermal (RawBT / Epson / Brother).',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondaryFor(context),
                  ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.receipt_rounded, size: 16),
                  label: const Text('PDF Thermal 58mm'),
                  onPressed: _isBusy
                      ? null
                      : () => _printViaSystem(ReceiptPdfFormat.thermal58),
                ),
                ActionChip(
                  avatar: const Icon(Icons.receipt_long_rounded, size: 16),
                  label: const Text('PDF Thermal 80mm'),
                  onPressed: _isBusy
                      ? null
                      : () => _printViaSystem(ReceiptPdfFormat.thermal80),
                ),
                ActionChip(
                  avatar: const Icon(Icons.description_rounded, size: 16),
                  label: const Text('PDF Faktur A4'),
                  onPressed: _isBusy
                      ? null
                      : () => _printViaSystem(ReceiptPdfFormat.a4),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareReceiptSheet extends StatefulWidget {
  final ReceiptData receipt;
  final ReceiptPdfFormat initialFormat;

  const _ShareReceiptSheet({
    required this.receipt,
    required this.initialFormat,
  });

  @override
  State<_ShareReceiptSheet> createState() => _ShareReceiptSheetState();
}

class _ShareReceiptSheetState extends State<_ShareReceiptSheet> {
  final _pdfService = const ReceiptPdfService();
  late ReceiptPdfFormat _selectedFormat;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _selectedFormat = widget.initialFormat;
  }

  Future<void> _sharePdf() async {
    setState(() => _isBusy = true);
    try {
      await _pdfService.sharePdf(widget.receipt, _selectedFormat);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File PDF belum dapat dibagikan. Silakan coba lagi.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _previewOrSavePdf() async {
    setState(() => _isBusy = true);
    try {
      await _pdfService.printViaSystemDialog(widget.receipt, _selectedFormat);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pratinjau PDF belum dapat dibuka. Silakan coba lagi.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _shareText() async {
    setState(() => _isBusy = true);
    try {
      await _pdfService.sharePlainText(widget.receipt);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Teks struk belum dapat dibagikan. Silakan coba lagi.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _copyText() async {
    await Clipboard.setData(ClipboardData(text: widget.receipt.toPlainText()));
    if (!mounted) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Teks struk pembayaran berhasil disalin ke clipboard.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.share_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bagikan & Ekspor Struk PDF',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Text(
                        'Kirim file PDF ke WhatsApp, Telegram, Email, atau simpan di HP',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondaryFor(context),
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              'Pilih Ukuran Dokumen PDF',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: ReceiptPdfFormat.values.map((format) {
                final selected = _selectedFormat == format;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: format == ReceiptPdfFormat.a4 ? 0 : 8,
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _isBusy
                          ? null
                          : () => setState(() => _selectedFormat = format),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.primaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected ? AppColors.primary : AppColors.outline,
                            width: selected ? 1.6 : 1,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              format.shortTag,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.textPrimaryFor(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              format == ReceiptPdfFormat.a4
                                  ? 'Faktur Resmi'
                                  : 'Struk Roll',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: AppColors.textSecondaryFor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // Primary: Share PDF to WhatsApp / Apps
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isBusy ? null : _sharePdf,
                icon: _isBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded, size: 20),
                label: Text(
                  _isBusy
                      ? 'Membuat File PDF...'
                      : 'Bagikan PDF (${_selectedFormat.shortTag}) ke WhatsApp / Lainnya',
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Save / Preview PDF
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isBusy ? null : _previewOrSavePdf,
                icon: const Icon(Icons.download_rounded, size: 19),
                label: Text(
                  'Pratinjau / Simpan PDF (${_selectedFormat.shortTag})',
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Share text & Copy text
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isBusy ? null : _shareText,
                    icon: const Icon(Icons.chat_outlined, size: 17),
                    label: const Text('Kirim Teks'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isBusy ? null : _copyText,
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Salin Teks'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PaperSizeOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _PaperSizeOptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.outline,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: selected
                  ? AppColors.primary
                  : AppColors.textSecondaryFor(context),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? AppColors.primary
                          : AppColors.textPrimaryFor(context),
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textSecondaryFor(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoHintCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _InfoHintCard({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariantFor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                ),
                child: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _MiniBadge({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
