import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drift/drift.dart' as drift;
import '../../services/session_service.dart';
import '../../services/receipt_service.dart';
import '../../services/local_db.dart';
import '../../core/app_colors.dart';
import '../../widgets/top_nav_bar.dart';
import '../../utils/app_logger.dart';
import 'dart:io';


class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  bool _isProcessing = false;
  List<LocalShiftReport> _history = [];
  String _currentDbPath = "Loading...";

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _getDatabaseLocation();
  }

  void _getDatabaseLocation() {
    final path = File(Platform.resolvedExecutable).parent.path;
    setState(() => _currentDbPath = path);
  }

  Future<void> _loadHistory() async {
    final results = await (localDb.select(localDb.localShiftReports)
      ..orderBy([(t) => drift.OrderingTerm.desc(t.createdAt)]))
        .get();
    if (mounted) setState(() => _history = results);
  }

  /// 1. REPRINT HISTORICAL REPORT
  Future<void> _reprint(LocalShiftReport report) async {
    final endTime = report.createdAt;

    // FIX 1: Use isSmallerThan for DateTime columns in Drift
    final shiftSales = await (localDb.select(localDb.localSales)
      ..where((t) => t.cashierId.equals(SessionService.cashierId ?? ''))
    // FIX: Convert DateTime to String for comparison
      ..where((t) => t.createdAt.isSmallerThanValue(endTime.toIso8601String()))
      ..orderBy([(t) => drift.OrderingTerm.desc(t.createdAt)])
      ..limit(100))
        .get();

    Map<String, double> reprintBreakdown = {};
    String firstInv = "N/A";
    String lastInv = "N/A";
    DateTime startTime = endTime;

    if (shiftSales.isNotEmpty) {
      // FIX 2: Handle Nullable Strings with ?? default
      firstInv = shiftSales.last.invoiceNumber ?? "N/A";
      lastInv = shiftSales.first.invoiceNumber ?? "N/A";

      // FIX 3: createdAt is already a DateTime object in your Drift setup
      startTime = shiftSales.last.createdAt;

      for (var sale in shiftSales) {
        if (sale.isVoid == true) continue;
        String method = sale.paymentMethod.toUpperCase().trim();
        reprintBreakdown[method] = (reprintBreakdown[method] ?? 0) + sale.totalAmount;
      }
    }

    await ReceiptService.printXZReport(
      type: report.type,
      startTime: startTime,
      endTime: endTime,
      firstInv: firstInv,
      lastInv: lastInv,
      totalSales: report.totalSales,
      cashSales: reprintBreakdown['CASH'] ?? 0.0,
      walletSales: totalSalesByKeyword(reprintBreakdown, ['MAYA', 'GCASH', 'SARIPAY', 'WALLET']),
      bankSales: totalSalesByKeyword(reprintBreakdown, ['BANK', 'TRANSFER']),
      creditSales: totalSalesByKeyword(reprintBreakdown, ['CREDIT']),
      voidSales: report.totalVoid,
      actualCashOnHand: report.actualCash,
      expectedCash: report.expectedCash,
      variance: report.variance,
      paymentsByMethod: reprintBreakdown,
      openingFloat: SessionService.openingBalance,
      transactionCount: shiftSales.length,
      cashierName: report.cashierName,
    );
  }

  double totalSalesByKeyword(Map<String, double> data, List<String> keywords) {
    double total = 0;
    data.forEach((method, amount) {
      if (keywords.any((k) => method.contains(k))) total += amount;
    });
    return total;
  }

  /// 2. GENERATE NEW REPORT
  Future<void> _generateShiftReport(BuildContext context, String type) async {
    final storeId = SessionService.storeId;
    final cashierId = SessionService.cashierId;
    if (storeId == null || cashierId == null) return;

    Map<String, dynamic>? countData;
    if (type == 'Z') {
      countData = await _showZConfirmDialog(context);
      if (countData == null) return;
    }

    setState(() => _isProcessing = true);

    try {
      final now = DateTime.now();
      // FIX 4: Use isBiggerOrEqualValue for DateTime
      final shiftStart = SessionService.shiftStartTime ?? now.subtract(const Duration(minutes: 1));

      final sales = await (localDb.select(localDb.localSales)
        ..where((t) => t.cashierId.equals(cashierId))
      // FIX: Convert shiftStart to String for comparison
        ..where((t) => t.createdAt.isBiggerOrEqualValue(shiftStart.toIso8601String())))
          .get();

      if (sales.isEmpty) {
        appLogger.w("No local sales found for the current shift period.");
      }

      Map<String, double> breakdown = {};
      double totalSales = 0;
      double totalVoid = 0;
      double cashHeader = 0;
      double walletHeader = 0;
      double bankHeader = 0;
      double creditHeader = 0;

      for (var sale in sales) {
        double amt = sale.totalAmount;
        if (sale.isVoid == true) {
          totalVoid += amt;
          continue;
        }

        totalSales += amt;
        String method = sale.paymentMethod.toUpperCase().trim();
        breakdown[method] = (breakdown[method] ?? 0) + amt;

        if (method == 'CASH') {
          cashHeader += amt;
        } else if (method.contains('MAYA') || method.contains('GCASH') || method.contains('SARIPAY') || method.contains('WALLET')) {
          walletHeader += amt;
        } else if (method.contains('BANK') || method.contains('TRANSFER')) {
          bankHeader += amt;
        } else if (method.contains('CREDIT')) {
          creditHeader += amt;
        }
      }

      // FIX 5: Handle Nullable Invoice Numbers
      String firstInv = sales.isNotEmpty ? (sales.first.invoiceNumber ?? "N/A") : "N/A";
      String lastInv = sales.isNotEmpty ? (sales.last.invoiceNumber ?? "N/A") : "N/A";

      double expectedCash = cashHeader + SessionService.openingBalance;
      double actualCash = countData?['total'] ?? 0.0;
      double variance = actualCash - expectedCash;

      await localDb.into(localDb.localShiftReports).insert(
        LocalShiftReportsCompanion.insert(
          type: type,
          totalSales: totalSales,
          totalVoid: totalVoid,
          expectedCash: expectedCash,
          actualCash: actualCash,
          variance: variance,
          cashierName: SessionService.cashierName ?? 'Staff',
          createdAt: drift.Value(now), // Explicitly add this if history is empty
        ),
      );

      try {
        await Supabase.instance.client.from('shift_reports').insert({
          'store_id': storeId,
          'cashier_name': SessionService.cashierName,
          'total_sales': totalSales,
          'total_void': totalVoid,
          'expected_cash': expectedCash,
          'actual_cash': actualCash,
          'variance': variance,
          'type': type,
        });
      } catch (e) {
        appLogger.e("Cloud Sync Error during report: $e");
      }

      await ReceiptService.printXZReport(
        type: type,
        startTime: shiftStart,
        endTime: now,
        firstInv: firstInv,
        lastInv: lastInv,
        totalSales: totalSales,
        cashSales: cashHeader,
        walletSales: walletHeader,
        bankSales: bankHeader,
        creditSales: creditHeader,
        voidSales: totalVoid,
        actualCashOnHand: actualCash,
        expectedCash: expectedCash,
        variance: variance,
        paymentsByMethod: breakdown,
        openingFloat: SessionService.openingBalance,
        transactionCount: sales.length,
        cashierName: SessionService.cashierName ?? 'Staff',
      );

      await _loadHistory();
      if (type == 'Z' && mounted) _handleEndShift();

    } catch (e, stack) {
      // Logs the error to both console and the local .log file
      appLogger.e("Report Error: $e", error: e, stackTrace: stack);
      debugPrint("Detailed Report Error: $e");
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  // ... [Keep _showZConfirmDialog, _handleEndShift, and build method from original] ...
  Future<Map<String, dynamic>?> _showZConfirmDialog(BuildContext context) async {
    final Map<String, TextEditingController> ctrls = {
      '1000': TextEditingController(), '500': TextEditingController(),
      '200': TextEditingController(), '100': TextEditingController(),
      '50': TextEditingController(), '20': TextEditingController(),
      'coins': TextEditingController(),
    };

    return await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(builder: (context, setDialogState) {
        double calculateTotal() {
          double total = 0;
          ctrls.forEach((key, controller) {
            double val = double.tryParse(controller.text) ?? 0;
            total += (key == 'coins') ? val : (val * double.parse(key));
          });
          return total;
        }

        return AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: const Text("End of Shift Cash Count", style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: 350,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...ctrls.entries.map((e) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: TextField(
                      controller: e.value,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.white),
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: e.key == 'coins' ? "Total Coins (₱)" : "Qty of ₱${e.key} Bills",
                        labelStyle: const TextStyle(color: Colors.white54),
                        prefixText: e.key == 'coins' ? "₱ " : "x ",
                        filled: true,
                        fillColor: Colors.black26,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  )),
                  const Divider(color: Colors.white24, height: 30),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text("TOTAL COUNT:", style: TextStyle(color: Colors.white70)),
                      Text("₱${calculateTotal().toStringAsFixed(2)}",
                          style: const TextStyle(color: Colors.greenAccent, fontSize: 20, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, null), child: const Text("CANCEL")),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(context, {'total': calculateTotal()}),
              child: const Text("SUBMIT & CLOSE"),
            ),
          ],
        );
      }),
    );
  }

  void _handleEndShift() async {
    SessionService.clearSession();
    await Supabase.instance.client.auth.signOut();
    if (mounted) Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/reports'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(40.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Shift Summary & Closing",
                      style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  const Text("Review your sales performance and generate shift reports.",
                      style: TextStyle(color: Colors.white38)),
                  const SizedBox(height: 30),

                  // RELOCATED: Opening Float and Session Info Header
                  _buildRelocatedHeader(),

                  const SizedBox(height: 40),

                  Row(
                    children: [
                      _reportCard("X-Reading", "View mid-shift totals.", Icons.assessment_outlined, Colors.blueAccent, () => _generateShiftReport(context, 'X')),
                      const SizedBox(width: 20),
                      _reportCard("Z-Reading", "Final closing and logout.", Icons.summarize_rounded, Colors.redAccent, () => _generateShiftReport(context, 'Z')),
                    ],
                  ),
                  const SizedBox(height: 40),

                  const Text("Recent Shift History",
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 15),

                  // History List - Now fully visible in the scroll flow
                  if (_history.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: Text("No shift history found.", style: TextStyle(color: Colors.white24))),
                    )
                  else
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _history.length,
                      itemBuilder: (context, index) {
                        final item = _history[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withAlpha(13)), // Fix for withOpacity warning
                          ),
                          child: ListTile(
                            leading: Icon(
                              item.type == 'Z' ? Icons.lock_clock : Icons.update,
                              color: item.type == 'Z' ? Colors.redAccent : Colors.blueAccent,
                            ),
                            title: Text("${item.type}-Reading Report", style: const TextStyle(color: Colors.white)),
                            subtitle: Text("${item.createdAt.toString().substring(0, 16)} | Closed by: ${item.cashierName}",
                                style: const TextStyle(color: Colors.white54)),
                            trailing: IconButton(
                                icon: const Icon(Icons.print, color: Colors.blueAccent),
                                onPressed: () => _reprint(item)
                            ),
                          ),
                        );
                      },
                    ),
                  // --- ADD THIS CODE STARTING HERE ---
                  const SizedBox(height: 50),
                  const Divider(color: Colors.white10),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        const Icon(Icons.folder_open, color: Colors.white24, size: 14),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "App/DB Location: $_currentDbPath",
                            style: const TextStyle(
                                color: Colors.white24,
                                fontSize: 10,
                                fontStyle: FontStyle.italic
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        ],
      ),
    );
  }


// The new relocated widget
  Widget _buildRelocatedHeader() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.blueAccent.withAlpha(25), // Updated from withOpacity
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blueAccent.withAlpha(50)),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance_wallet, color: Colors.blueAccent, size: 28),
          const SizedBox(width: 15),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("DRAWER STARTING FLOAT", style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold)),
              Text("₱${SessionService.openingBalance.toStringAsFixed(2)}",
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            ],
          ),
          const Spacer(),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text("ACTIVE CASHIER", style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold)),
              Text(SessionService.cashierName ?? 'Staff',
                  style: const TextStyle(color: Colors.white, fontSize: 16)),
            ],
          ),
        ],
      ),
    );
  }


  Widget _reportCard(String title, String desc, IconData icon, Color color, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: _isProcessing ? null : onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(color: const Color(0xFF1E293B), borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white.withValues(alpha: 0.05))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 40),
              const SizedBox(height: 20),
              Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(desc, style: const TextStyle(color: Colors.white54, height: 1.4)),
              const SizedBox(height: 30),
              if (_isProcessing) const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) else Text("GENERATE REPORT", style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}