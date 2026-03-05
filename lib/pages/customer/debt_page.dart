import 'package:flutter/material.dart';
import 'package:drift/drift.dart' as drift;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/local_db.dart';
import '../../services/sync_service.dart';
import '../../services/receipt_service.dart';
import '../../services/session_service.dart';
import '../../core/app_colors.dart';
import '../../widgets/top_nav_bar.dart';

class DebtPage extends StatefulWidget {
  const DebtPage({super.key});

  @override
  State<DebtPage> createState() => _DebtPageState();
}

class _DebtPageState extends State<DebtPage> with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  List<LocalCustomer> _allDebtors = [];
  List<LocalCustomer> _filteredDebtors = [];
  List<Map<String, dynamic>> _paymentHistoryWithNames = [];
  late TabController _tabController;

  final TextEditingController _searchController = TextEditingController();
  final NumberFormat _currencyFormatter = NumberFormat("#,##0.00", "en_US");

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _refreshData();
  }

  Future<void> _refreshData() async {
    setState(() => _isLoading = true);
    await _fetchDebtors();
    await _fetchHistory();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _fetchDebtors() async {
    try {
      // Query all customers with balance > 0
      final data = await (localDb.select(localDb.localCustomers)
        ..where((t) => t.currentBalance.isBiggerThanValue(0))
        ..orderBy([(t) => drift.OrderingTerm(expression: t.currentBalance, mode: drift.OrderingMode.desc)]))
          .get();

      if (mounted) {
        setState(() {
          _allDebtors = data;
          _filteredDebtors = data;
        });
      }
    } catch (e) {
      debugPrint("Error fetching debtors: $e");
    }
  }

  void _onSearchChanged(String query) {
    setState(() {
      _filteredDebtors = _allDebtors.where((debtor) {
        final name = debtor.fullName.toLowerCase();
        final phone = (debtor.phoneNumber ?? "").toLowerCase();
        final email = (debtor.email ?? "").toLowerCase();
        final searchLower = query.toLowerCase();
        return name.contains(searchLower) ||
            phone.contains(searchLower) ||
            email.contains(searchLower);
      }).toList();
    });
  }

  Future<void> _fetchHistory() async {
    try {
      final query = localDb.select(localDb.localDebtPayments).join([
        drift.leftOuterJoin(
          localDb.localCustomers,
          localDb.localCustomers.id.equalsExp(localDb.localDebtPayments.customerId),
        ),
      ])
        ..orderBy([drift.OrderingTerm(expression: localDb.localDebtPayments.createdAt, mode: drift.OrderingMode.desc)])
        ..limit(100); // Increased limit for better history visibility

      final result = await query.get();

      if (mounted) {
        setState(() {
          _paymentHistoryWithNames = result.map((row) {
            final payment = row.readTable(localDb.localDebtPayments);
            final customer = row.readTableOrNull(localDb.localCustomers);

            return {
              'payment': payment,
              'customerName': customer?.fullName ?? "Unknown (ID: ${payment.customerId})",
            };
          }).toList();
        });
      }
    } catch (e) {
      debugPrint("Error fetching history: $e");
    }
  }

  void _showPaymentDialog(LocalCustomer debtor) {
    final amountCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text("Post Payment: ${debtor.fullName}", style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Outstanding Debt: ₱${_currencyFormatter.format(debtor.currentBalance)}",
                style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            TextField(
              controller: amountCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(color: Colors.white, fontSize: 20),
              decoration: InputDecoration(
                labelText: "Payment Amount",
                labelStyle: const TextStyle(color: Colors.white38),
                prefixText: "₱ ",
                filled: true,
                fillColor: Colors.black12,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("CANCEL", style: TextStyle(color: Colors.white38))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            onPressed: () async {
              final double payAmt = double.tryParse(amountCtrl.text) ?? 0;
              if (payAmt <= 0 || payAmt > debtor.currentBalance) return;

              try {
                final double remainingBalance = debtor.currentBalance - payAmt;
                final String paymentId = 'PAY-${DateTime.now().millisecondsSinceEpoch}';

                await localDb.transaction(() async {
                  // UPDATE LOCAL BALANCE & MARK DIRTY
                  await (localDb.update(localDb.localCustomers)
                    ..where((t) => t.id.equals(debtor.id)))
                      .write(LocalCustomersCompanion(
                    currentBalance: drift.Value(remainingBalance),
                    isDirty: const drift.Value(true), // Protects from cloud overwrite
                  ));

                  await localDb.into(localDb.localDebtPayments).insert(
                    LocalDebtPaymentsCompanion.insert(
                      id: paymentId,
                      customerId: debtor.id,
                      storeId: drift.Value(SessionService.storeId),
                      cashierId: drift.Value(SessionService.cashierId),
                      amountPaid: payAmt,
                      newBalance: remainingBalance,
                      createdAt: drift.Value(DateTime.now()),
                    ),
                  );
                });

                _printRepaymentReceipt(debtor, payAmt, paymentId);

                // Trigger cloud push immediately
                await SyncService.pushOfflineCustomerBalances();

                if (mounted) {
                  Navigator.pop(context);
                  _refreshData();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Payment Recorded Successfully")));
                }
              } catch (e) {
                debugPrint("Payment Error: $e");
              }
            },
            child: const Text("CONFIRM PAYMENT"),
          ),
        ],
      ),
    );
  }

  Future<void> _printRepaymentReceipt(dynamic debtor, double amount, String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String storeName = prefs.getString('receipt_store_name') ?? SessionService.storeName ?? "JUMONG POS";

      await ReceiptService.generateAndPrintReceipt(
        cartItems: [{
          'name': 'DEBT REPAYMENT',
          'quantity': 1,
          'price_at_sale': amount,
          'line_total': amount,
        }],
        subtotal: amount,
        total: amount,
        paymentMethod: 'CASH (DEBT)',
        saleId: id,
        customerName: debtor is LocalCustomer ? debtor.fullName : "Customer",
        storeName: storeName,
        cashierName: SessionService.cashierName ?? "Staff",
      );
    } catch (e) {
      debugPrint("Print Error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    double totalReceivable = _allDebtors.fold(0, (sum, d) => sum + d.currentBalance);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/debt'),
          _buildSummaryCard(totalReceivable),

          // SEARCH BAR
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: "Search by name, phone, or email...",
                hintStyle: const TextStyle(color: Colors.white24),
                prefixIcon: const Icon(Icons.search, color: Colors.orangeAccent),
                filled: true,
                fillColor: AppColors.cardBackground,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),

          TabBar(
            controller: _tabController,
            indicatorColor: Colors.orangeAccent,
            labelColor: Colors.orangeAccent,
            unselectedLabelColor: Colors.white38,
            tabs: const [
              Tab(text: "ACTIVE DEBTORS"),
              Tab(text: "PAYMENT HISTORY"),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildDebtorTab(),
                _buildHistoryTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(double total) {
    return Container(
      margin: const EdgeInsets.fromLTRB(25, 20, 25, 10),
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          const CircleAvatar(backgroundColor: Colors.orangeAccent, child: Icon(Icons.account_balance_wallet, color: Colors.white)),
          const SizedBox(width: 20),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("TOTAL RECEIVABLES", style: TextStyle(color: Colors.white38, fontSize: 12, fontWeight: FontWeight.bold)),
              Text("₱${_currencyFormatter.format(total)}", style: const TextStyle(color: Colors.orangeAccent, fontSize: 28, fontWeight: FontWeight.bold)),
            ],
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () => _refreshData(),
            icon: const Icon(Icons.refresh),
            label: const Text("REFRESH"),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent),
          )
        ],
      ),
    );
  }

  Widget _buildDebtorTab() {
    return _isLoading
        ? const Center(child: CircularProgressIndicator())
        : _filteredDebtors.isEmpty
        ? const Center(child: Text("No debtors found.", style: TextStyle(color: Colors.white24)))
        : ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
      itemCount: _filteredDebtors.length,
      itemBuilder: (context, i) {
        final d = _filteredDebtors[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: AppColors.cardBackground, borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            contentPadding: const EdgeInsets.all(15),
            title: Text(d.fullName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            subtitle: Text(d.phoneNumber ?? 'No Contact', style: const TextStyle(color: Colors.white38)),
            trailing: Text("₱${_currencyFormatter.format(d.currentBalance)}",
                style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 18)),
            onTap: () => _showPaymentDialog(d),
          ),
        );
      },
    );
  }

  Widget _buildHistoryTab() {
    return _isLoading
        ? const Center(child: CircularProgressIndicator())
        : _paymentHistoryWithNames.isEmpty
        ? const Center(child: Text("No history found.", style: TextStyle(color: Colors.white24)))
        : ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
      itemCount: _paymentHistoryWithNames.length,
      itemBuilder: (context, i) {
        final data = _paymentHistoryWithNames[i];
        final p = data['payment'] as LocalDebtPayment;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: AppColors.cardBackground, borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.person_outline, color: Colors.orangeAccent),
            title: Text(data['customerName'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            subtitle: Text(DateFormat('MMM dd, yyyy - hh:mm a').format(p.createdAt), style: const TextStyle(color: Colors.white38, fontSize: 11)),
            trailing: Text("- ₱${_currencyFormatter.format(p.amountPaid)}", style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }
}