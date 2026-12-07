import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/di/injection_container.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/models/receipt_data.dart';
import '../../data/services/receipt_pdf_service.dart';
import '../../data/services/thermal_printer_service.dart';
import '../widgets/receipt_action_sheets.dart';

/// Struk Pembayaran Digital Skilloka
/// Memiliki 2 Template:
/// 1. Printer Thermal (POS 58mm Kecil & 80mm Besar)
/// 2. Printer Besar (Invoice Resmi A4 Standard Format)
class DigitalReceiptScreen extends StatefulWidget {
  final String bookingId;
  final Map<String, dynamic>? initialData;

  const DigitalReceiptScreen({
    super.key,
    required this.bookingId,
    this.initialData,
  });

  @override
  State<DigitalReceiptScreen> createState() => _DigitalReceiptScreenState();
}

class _DigitalReceiptScreenState extends State<DigitalReceiptScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _thermalService = ThermalPrinterService();

  bool _isLoading = true;
  late ReceiptData _receipt;
  late ThermalPaperWidth _thermalPaperWidth;

  String get _safeBookingId =>
      widget.bookingId.replaceAll(':id', '').replaceAll(':', '');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _receipt = ReceiptData.initial(bookingId: widget.bookingId);
    _thermalPaperWidth = _thermalService.savedPaperWidth;

    if (widget.initialData != null) {
      _receipt = ReceiptData.fromJson(
        widget.initialData!,
        fallbackBookingId: widget.bookingId,
      );
      _isLoading = false;
    } else {
      _fetchReceiptData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchReceiptData() async {
    try {
      final apiClient = sl<ApiClient>();
      final res = await apiClient.get('/bookings/$_safeBookingId');
      if (!mounted) return;
      if (res.statusCode == 200) {
        final raw = res.data;
        final Map<String, dynamic>? data = (raw is Map && raw['data'] is Map)
            ? Map<String, dynamic>.from(raw['data'] as Map)
            : (raw is Map ? Map<String, dynamic>.from(raw) : null);

        if (data != null) {
          setState(() {
            _receipt = ReceiptData.fromJson(
              data,
              fallbackBookingId: widget.bookingId,
            );
            _isLoading = false;
          });
          return;
        }
      }
      setState(() => _isLoading = false);
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  ReceiptPdfFormat get _activePdfFormat {
    if (_tabController.index == 1) return ReceiptPdfFormat.a4;
    return _thermalPaperWidth == ThermalPaperWidth.mm58
        ? ReceiptPdfFormat.thermal58
        : ReceiptPdfFormat.thermal80;
  }

  Future<void> _printReceipt() async {
    if (_isLoading) return;
    HapticFeedback.lightImpact();
    await showThermalPrintSheet(
      context: context,
      receipt: _receipt,
      initialPaperWidth: _thermalPaperWidth,
      activeTabIndex: _tabController.index,
      onPaperWidthChanged: (width) {
        if (mounted) {
          setState(() => _thermalPaperWidth = width);
        }
      },
      onConnectionChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _shareReceipt() async {
    if (_isLoading) return;
    HapticFeedback.lightImpact();
    await showShareReceiptSheet(
      context: context,
      receipt: _receipt,
      initialFormat: _activePdfFormat,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Struk Pembayaran Digital'),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Bagikan PDF / Struk',
            onPressed: _isLoading ? null : _shareReceipt,
          ),
          IconButton(
            icon: const Icon(Icons.print_rounded),
            tooltip: 'Cetak Struk',
            onPressed: _isLoading ? null : _printReceipt,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(50),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.outline.withValues(alpha: 0.5)),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(9),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.3),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: Colors.white,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              tabs: const [
                Tab(
                  iconMargin: EdgeInsets.zero,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.receipt_long_rounded, size: 15),
                      SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Struk Thermal (POS)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Tab(
                  iconMargin: EdgeInsets.zero,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.description_rounded, size: 15),
                      SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'Faktur A4 Resmi',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildSmallThermalTemplate(context),
                _buildLargeA4InvoiceTemplate(context),
              ],
            ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.of(context).padding.bottom,
        ),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          border: Border(top: BorderSide(color: AppColors.outline.withValues(alpha: 0.5))),
        ),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isLoading ? null : _shareReceipt,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text(
                  'Bagikan PDF',
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isLoading ? null : _printReceipt,
                icon: const Icon(Icons.print_rounded, size: 18),
                label: const Text(
                  'Cetak Struk',
                  overflow: TextOverflow.ellipsis,
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TEMPLATE 1: PRINTER THERMAL (58mm KECIL / 80mm BESAR)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildSmallThermalTemplate(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final connectedPrinter = _thermalService.connectedName;
    final savedPrinter = _thermalService.savedPrinterName;
    final is58 = _thermalPaperWidth == ThermalPaperWidth.mm58;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      child: Column(
        children: [
          // Toolbar Ukuran Kertas (58mm Kecil vs 80mm Besar) + Status Printer
          Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.outline.withValues(alpha: 0.6)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      connectedPrinter != null
                          ? Icons.bluetooth_connected_rounded
                          : Icons.print_outlined,
                      size: 18,
                      color: connectedPrinter != null
                          ? AppColors.success
                          : AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        connectedPrinter != null
                            ? 'Terhubung: $connectedPrinter'
                            : (savedPrinter != null
                                ? 'Printer terakhir: $savedPrinter (Tap Cetak)'
                                : 'Hubungkan ke Printer Thermal 58mm / 80mm'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: connectedPrinter != null
                              ? AppColors.success
                              : AppColors.textPrimaryFor(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: _printReceipt,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        connectedPrinter != null ? 'Ganti' : 'Hubungkan',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariantFor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _PaperTogglePill(
                          label: 'Thermal Kecil (58mm)',
                          selected: is58,
                          onTap: () {
                            setState(() => _thermalPaperWidth = ThermalPaperWidth.mm58);
                            _thermalService.savePaperWidth(ThermalPaperWidth.mm58);
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _PaperTogglePill(
                          label: 'Thermal Besar (80mm)',
                          selected: !is58,
                          onTap: () {
                            setState(() => _thermalPaperWidth = ThermalPaperWidth.mm80);
                            _thermalService.savePaperWidth(ThermalPaperWidth.mm80);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Preview Kertas Thermal
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: _thermalPaperWidth.previewWidth,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildThermalPaperTearEdge(top: true),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: is58 ? 14 : 20,
                      vertical: 14,
                    ),
                    child: Column(
                      children: [
                        Text(
                          'SKILLOKA INDONESIA',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w900,
                            fontSize: is58 ? 15.5 : 18,
                            letterSpacing: 1.2,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Pusat Pelatihan Vokasi Indramayu\nWebsite: skilloka.my.id',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: is58 ? 10 : 11,
                            color: Colors.black54,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildDashedLine(),
                        const SizedBox(height: 8),

                        _buildThermalRow(
                          'NO BUKTI',
                          '#${_receipt.bookingCode.toUpperCase()}',
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        _buildThermalRow(
                          'TANGGAL',
                          _receipt.paidAt,
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        _buildThermalRow(
                          'KASIR/SISTEM',
                          'ONLINE / MIDTRANS',
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        _buildThermalRow(
                          'SISWA',
                          _receipt.userName.toUpperCase(),
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        _buildThermalRow(
                          'NO HP',
                          _receipt.userPhone,
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        const SizedBox(height: 8),
                        _buildDashedLine(),
                        const SizedBox(height: 10),

                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _receipt.courseTitle,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w800,
                              fontSize: is58 ? 12 : 13,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Mitra: ${_receipt.lpkName}',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: is58 ? 10 : 11,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        _buildThermalRow(
                          '1 x Kursus Reguler',
                          ReceiptData.formatRupiah(_receipt.coursePrice),
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        if (_receipt.subscriptionFee > 0)
                          _buildThermalRow(
                            'Langganan Materi',
                            ReceiptData.formatRupiah(_receipt.subscriptionFee),
                            fontSize: is58 ? 10.5 : 11.5,
                          ),
                        _buildThermalRow(
                          'Biaya Platform / Admin',
                          ReceiptData.formatRupiah(_receipt.adminFee),
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        const SizedBox(height: 8),
                        _buildDashedLine(),
                        const SizedBox(height: 8),

                        _buildThermalRow(
                          'TOTAL BAYAR',
                          ReceiptData.formatRupiah(_receipt.totalAmount),
                          isBold: true,
                          fontSize: is58 ? 13 : 15,
                        ),
                        _buildThermalRow(
                          'METODE',
                          _receipt.paymentMethod,
                          fontSize: is58 ? 10.5 : 11.5,
                        ),
                        const SizedBox(height: 10),

                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.black87, width: 2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '*** L U N A S ***',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w900,
                              fontSize: is58 ? 14 : 16,
                              letterSpacing: 2,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        QrImageView(
                          data: _receipt.posQrPayload,
                          version: QrVersions.auto,
                          size: is58 ? 96 : 110,
                          gapless: true,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'KODE REF: ${_receipt.bookingCode}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.black54,
                            letterSpacing: 1,
                          ),
                        ),

                        const SizedBox(height: 12),
                        _buildDashedLine(),
                        const SizedBox(height: 8),

                        const Text(
                          'Simpan struk ini sebagai bukti pembayaran sah.\n'
                          'Tunjukkan ke admin LPK saat hari pelatihan.\n'
                          '-- LAYANAN KONSUMEN: 0812-3456-7890 --',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9.5,
                            color: Colors.black54,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                  _buildThermalPaperTearEdge(top: false),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // TEMPLATE 2: PRINTER BESAR (INVOICE RESMI A4 STANDARD FORMAT)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildLargeA4InvoiceTemplate(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 620),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFCBD5E1)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.school_rounded, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SKILLOKA INDONESIA',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.3,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Platform Kursus & Pelatihan Vokasi Resmi\nIndramayu, Jawa Barat • support@skilloka.my.id',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF64748B),
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'FAKTUR RESMI',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _receipt.invoiceCode,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(color: Color(0xFFE2E8F0), thickness: 1.2),
              const SizedBox(height: 12),

              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'DITUJUKAN KEPADA:',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF64748B),
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _receipt.userName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'No. HP: ${_receipt.userPhone}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Status: Terverifikasi',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF10B981),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'RINCIAN TRANSAKSI:',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF64748B),
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tgl: ${_receipt.paidAt}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF0F172A)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Metode: ${_receipt.paymentMethod}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF0F172A)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Jadwal: ${_receipt.scheduleDate}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF0F172A)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
                      ),
                      child: const Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: Text(
                              'NO',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 5,
                            child: Text(
                              'DESKRIPSI KURSUS',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              'MITRA LPK',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              'TOTAL',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Color(0xFFCBD5E1)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const SizedBox(
                            width: 22,
                            child: Text(
                              '1',
                              style: TextStyle(fontSize: 11, color: Color(0xFF0F172A)),
                            ),
                          ),
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _receipt.courseTitle,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11.5,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _receipt.hasSubscription
                                      ? 'Paket Pelatihan + Langganan & Sertifikat'
                                      : 'Paket Pelatihan + Sertifikat Resmi',
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 3,
                            child: Text(
                              _receipt.lpkName,
                              style: const TextStyle(fontSize: 11, color: Color(0xFF334155)),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 3,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                ReceiptData.formatRupiah(_receipt.coursePrice),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    _buildInvoiceSummaryRow(
                      'Subtotal Biaya Kursus:',
                      ReceiptData.formatRupiah(_receipt.coursePrice),
                    ),
                    if (_receipt.subscriptionFee > 0)
                      _buildInvoiceSummaryRow(
                        'Fitur Langganan (Materi & Absensi):',
                        ReceiptData.formatRupiah(_receipt.subscriptionFee),
                      ),
                    _buildInvoiceSummaryRow(
                      'Biaya Administrasi & Gateway:',
                      ReceiptData.formatRupiah(_receipt.adminFee),
                    ),
                    _buildInvoiceSummaryRow('Pajak PPN (0%):', 'Rp 0'),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Divider(color: Color(0xFFCBD5E1)),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'TOTAL PEMBAYARAN:',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12.5,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            ReceiptData.formatRupiah(_receipt.totalAmount),
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  children: [
                    QrImageView(
                      data: _receipt.invoiceVerifyUrl,
                      version: QrVersions.auto,
                      size: 60,
                      gapless: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.verified_rounded, color: Color(0xFF059669), size: 18),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'STATUS: LUNAS',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Color(0xFF047857),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'KODE REF: ${_receipt.invoiceCode}',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF065F46),
                            ),
                          ),
                          const Text(
                            'Diverifikasi secara digital oleh Skilloka Indonesia.',
                            style: TextStyle(fontSize: 9, color: Color(0xFF047857)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Expanded(
                    child: Text(
                      'Catatan:\nDokumen ini merupakan bukti pembayaran resmi yang '
                      'diterbitkan secara otomatis oleh sistem Skilloka Indonesia '
                      'dan sah tanpa tanda tangan basah.',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: Color(0xFF64748B),
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text(
                        'Pengelola Skilloka Indonesia,',
                        style: TextStyle(fontSize: 10, color: Color(0xFF475569)),
                      ),
                      const SizedBox(height: 32),
                      Container(
                        width: 120,
                        height: 1,
                        color: const Color(0xFF334155),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Finance & Operations Dept.',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThermalRow(
    String label,
    String value, {
    bool isBold = false,
    double fontSize = 11.5,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            flex: 4,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: fontSize,
                fontWeight: isBold ? FontWeight.w900 : FontWeight.w500,
                color: Colors.black87,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: fontSize,
                fontWeight: isBold ? FontWeight.w900 : FontWeight.w700,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoiceSummaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashedLine() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const dashWidth = 5.0;
        const dashSpace = 3.0;
        final count = (constraints.constrainWidth() / (dashWidth + dashSpace)).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(count, (_) {
            return const SizedBox(
              width: dashWidth,
              height: 1,
              child: DecoratedBox(decoration: BoxDecoration(color: Colors.black38)),
            );
          }),
        );
      },
    );
  }

  Widget _buildThermalPaperTearEdge({required bool top}) {
    return SizedBox(
      height: 8,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          const triangleWidth = 10.0;
          final count = (width / triangleWidth).floor();

          return Row(
            children: List.generate(count, (index) {
              return CustomPaint(
                size: const Size(triangleWidth, 8),
                painter: _ZigzagPainter(top: top),
              );
            }),
          );
        },
      ),
    );
  }
}

class _PaperTogglePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PaperTogglePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textSecondaryFor(context),
          ),
        ),
      ),
    );
  }
}

class _ZigzagPainter extends CustomPainter {
  final bool top;
  _ZigzagPainter({required this.top});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFF1F5F9)
      ..style = PaintingStyle.fill;

    final path = Path();
    if (top) {
      path.moveTo(0, 0);
      path.lineTo(size.width / 2, size.height);
      path.lineTo(size.width, 0);
      path.close();
    } else {
      path.moveTo(0, size.height);
      path.lineTo(size.width / 2, 0);
      path.lineTo(size.width, size.height);
      path.close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
