import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:drift/drift.dart' as drift;
import '../../services/session_service.dart';
import '../../services/receipt_service.dart';
import '../../services/local_db.dart';
import '../../services/sync_service.dart';
import '../../core/app_colors.dart';
import '../../widgets/top_nav_bar.dart';

class CustomerPage extends StatefulWidget {
  const CustomerPage({super.key});

  @override
  State<CustomerPage> createState() => _CustomerPageState();
}

class _CustomerPageState extends State<CustomerPage> {
  final _supabase = Supabase.instance.client;
  bool _isLoading = true;
  List<LocalCustomer> _allCustomers = [];
  List<LocalCustomer> _filteredCustomers = [];
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchCustomers();
  }

  Future<void> _fetchCustomers() async {
    try {
      final data = await (localDb.select(localDb.localCustomers)
        ..orderBy([(t) => drift.OrderingTerm(expression: t.fullName, mode: drift.OrderingMode.asc)]))
          .get();

      if (mounted) {
        setState(() {
          _allCustomers = data;
          _filteredCustomers = data;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error fetching local customers: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onSearchChanged(String query) {
    setState(() {
      _filteredCustomers = _allCustomers.where((c) {
        final name = c.fullName.toLowerCase();
        final phone = (c.phoneNumber ?? "").toLowerCase();
        return name.contains(query.toLowerCase()) || phone.contains(query.toLowerCase());
      }).toList();
    });
  }

  Future<void> _handleDeleteCustomer(LocalCustomer customer) async {
    final bool confirm = await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        title: const Text("Delete Customer?", style: TextStyle(color: Colors.white)),
        content: Text("Are you sure you want to delete ${customer.fullName}? This cannot be undone.",
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text("CANCEL", style: TextStyle(color: Colors.white38))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("DELETE", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    ) ?? false;

    if (!confirm) return;

    try {
      await _supabase.from('customers').delete().eq('id', customer.id);
      await (localDb.delete(localDb.localCustomers)..where((t) => t.id.equals(customer.id))).go();
      _fetchCustomers();
    } catch (e) {
      debugPrint("Delete Error: $e");
    }
  }

  void _showCustomerForm({LocalCustomer? customer}) {
    final isEdit = customer != null;
    final nameCtrl = TextEditingController(text: customer?.fullName);
    final phoneCtrl = TextEditingController(text: customer?.phoneNumber);
    final addressCtrl = TextEditingController(text: customer?.address);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(isEdit ? "Edit Customer" : "Add New Customer", style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildDialogField(nameCtrl, "Full Name", Icons.person_outline),
            const SizedBox(height: 12),
            _buildDialogField(phoneCtrl, "Phone Number", Icons.phone_outlined),
            const SizedBox(height: 12),
            _buildDialogField(addressCtrl, "Address", Icons.location_on_outlined),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context),
              child: const Text("CANCEL", style: TextStyle(color: Colors.white38))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () async {
              if (nameCtrl.text.isNotEmpty) {
                final messenger = ScaffoldMessenger.of(context);

                try {
                  if (isEdit) {
                    // 1. UPDATE LOCALLY FIRST WITH DIRTY FLAG
                    await (localDb.update(localDb.localCustomers)
                      ..where((t) => t.id.equals(customer.id)))
                        .write(LocalCustomersCompanion(
                      fullName: drift.Value(nameCtrl.text),
                      phoneNumber: drift.Value(phoneCtrl.text),
                      address: drift.Value(addressCtrl.text),
                      isDirty: const drift.Value(true), // Protect this profile update
                    ));
                  } else {
                    // Handle new customer as you already do
                    final data = {
                      'full_name': nameCtrl.text,
                      'phone_number': phoneCtrl.text,
                      'address': addressCtrl.text,
                      'store_id': SessionService.storeId
                    };
                    await _supabase.from('customers').insert(data);
                  }

                  if (mounted) Navigator.pop(context);

                  // 2. TRIGGER SYNC TO PUSH THE CHANGE
                  await SyncService.pushOfflineCustomerBalances(); // This handles dirty profile updates too
                  _fetchCustomers();

                  messenger.showSnackBar(
                    const SnackBar(content: Text("Customer saved successfully"), backgroundColor: Colors.green),
                  );
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(content: Text("Save Error: $e"), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text("SAVE CUSTOMER"),
          ),
        ],
      ),
    );
  }

  Widget _buildDialogField(TextEditingController ctrl, String label, IconData icon) {
    return TextField(
      controller: ctrl,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white38),
        prefixIcon: Icon(icon, color: Colors.white38, size: 20),
        filled: true,
        fillColor: Colors.black12,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.primary)),
      ),
    );
  }

  void _showCustomerHistory(LocalCustomer customer) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(customer.fullName,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                IconButton(
                    icon: const Icon(Icons.close, color: Colors.white38),
                    onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                "OUTSTANDING DEBT: ₱${customer.currentBalance.toStringAsFixed(2)}",
                style: const TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 550,
          height: 700,
          child: FutureBuilder(
            future: Future.wait<dynamic>([
              (localDb.select(localDb.localSales)
                ..where((t) => t.customerId.equals(customer.id)))
                  .get(),
              _supabase.from('debt_payments').select('*').eq('customer_id', customer.id),
              // NEW: Pull the audit trail of voids and partial returns
              (localDb.select(localDb.localStockMovements)
                ..where((t) => t.reason.equals('VOID_SALE') | t.reason.equals('VOID/RETURN')))
                  .get(),
            ]),
            builder: (context, AsyncSnapshot<List<dynamic>> snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final List<LocalSale> localSales = (snapshot.data?[0] as List<LocalSale>?) ?? [];
              final List cloudPayments = (snapshot.data?[1] as List?) ?? [];
              final List<LocalStockMovement> movements = (snapshot.data?[2] as List<LocalStockMovement>?) ?? [];

              // Link movements to this customer's receipts
              final refunds = movements.where((m) => localSales.any((s) => s.id == m.referenceId)).toList();

              double totalCollected = cloudPayments.fold(0.0, (sum, p) => sum + (p['amount_paid'] as num).toDouble());

              // Combine Sales, Payments, and the new Refund Trail
              final allTransactions = [...localSales, ...cloudPayments, ...refunds];

              allTransactions.sort((a, b) {
                final DateTime dateA = a is LocalSale ? a.createdAt : (a is LocalStockMovement ? a.createdAt : DateTime.parse(a['created_at']));
                final DateTime dateB = b is LocalSale ? b.createdAt : (b is LocalStockMovement ? b.createdAt : DateTime.parse(b['created_at']));
                return dateB.compareTo(dateA);
              });

              return Column(
                children: [
                  Expanded(
                    child: allTransactions.isEmpty
                        ? const Center(child: Text("No transactions found.", style: TextStyle(color: Colors.white24)))
                        : ListView.builder(
                      itemCount: allTransactions.length,
                      itemBuilder: (context, index) {
                        final trx = allTransactions[index];

                        if (trx is LocalStockMovement) {
                          return _buildRefundTile(trx); // Helper defined below
                        } else if (trx is LocalSale) {
                          return _buildSaleTile(trx); // Helper defined below
                        } else {
                          return _buildPaymentTile(trx); // Helper defined below
                        }
                      },
                    ),
                  ),

                  Container(
                    padding: const EdgeInsets.all(15),
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("TOTAL DEBT PAID BY CUSTOMER:",
                            style: TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.bold)),
                        Text("₱${totalCollected.toStringAsFixed(2)}",
                            style: const TextStyle(color: Colors.greenAccent, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // --- UI Helper Methods to fix "isn't defined" errors ---

  Widget _buildSaleTile(LocalSale sale) {
    final bool isVoided = sale.status == 'VOIDED';
    final bool isEdited = !isVoided && !sale.isSynced;

    return Card(
      color: AppColors.cardBackground,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Opacity(
        opacity: isVoided ? 0.5 : 1.0,
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: isVoided ? Colors.redAccent.withValues(alpha: 0.1) : (isEdited ? Colors.orangeAccent.withValues(alpha: 0.1) : Colors.blueAccent.withValues(alpha: 0.1)),
            child: Icon(Icons.receipt_long, color: isVoided ? Colors.redAccent : (isEdited ? Colors.orangeAccent : Colors.blueAccent), size: 18),
          ),
          title: Text(isVoided ? "Voided Purchase" : (isEdited ? "Partial Return / Edited" : "Purchase Receipt"),
              style: TextStyle(color: isVoided ? Colors.redAccent : (isEdited ? Colors.orangeAccent : Colors.white), fontWeight: FontWeight.bold, fontSize: 14)),
          subtitle: Text(DateFormat('MMM dd, yyyy • hh:mm a').format(sale.createdAt), style: const TextStyle(color: Colors.white38, fontSize: 11)),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text("₱${sale.totalAmount.toStringAsFixed(2)}",
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, decoration: isVoided ? TextDecoration.lineThrough : null)),
              if (isEdited) const Text("UPDATED", style: TextStyle(color: Colors.orangeAccent, fontSize: 9, fontWeight: FontWeight.bold)),
            ],
          ),
          onTap: isVoided ? null : () => ReceiptService.reprintSale(context, sale.id),
        ),
      ),
    );
  }

  Widget _buildRefundTile(LocalStockMovement move) {
    // SAFE SUBSTRING
    final String rawId = move.referenceId ?? "Unknown";
    final String displayId = rawId.length >= 5
        ? rawId.substring(0, 5).toUpperCase()
        : rawId.toUpperCase();

    return Card(
      color: AppColors.cardBackground,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Colors.orangeAccent, width: 0.5)
      ),
      child: ListTile(
        leading: const CircleAvatar(
            backgroundColor: Colors.orangeAccent,
            child: Icon(Icons.undo, color: Colors.black, size: 18)
        ),
        title: Text(
            move.reason == 'VOID_SALE' ? "Full Refund" : "Partial Return",
            style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 14)
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Ref: #$displayId", style: const TextStyle(color: Colors.white38, fontSize: 11)),
            Text(move.notes ?? "", style: const TextStyle(color: Colors.white70, fontSize: 11)), // Shows "Stock: 10 + 2..."
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text(
                "REFUNDED",
                style: TextStyle(color: Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold)
            ),
            const SizedBox(height: 2),
            Text(
              DateFormat('MMM dd').format(move.createdAt),
              style: const TextStyle(color: Colors.white24, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentTile(dynamic payment) {
    return Card(
      color: AppColors.cardBackground,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.greenAccent.withValues(alpha: 0.1),
          child: const Icon(Icons.payments_outlined, color: Colors.greenAccent, size: 18),
        ),
        title: const Text("Debt Payment Made", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Text(DateFormat('MMM dd, yyyy • hh:mm a').format(DateTime.parse(payment['created_at']).toLocal()),
            style: const TextStyle(color: Colors.white38, fontSize: 11)),
        trailing: Text("- ₱${(payment['amount_paid'] as num).toStringAsFixed(2)}",
            style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 15)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/customers'),
          _buildHeader(),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _filteredCustomers.isEmpty
                  ? const Center(child: Text("No customers found.", style: TextStyle(color: Colors.white24)))
                  : _buildCustomerGrid(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(25, 20, 25, 20),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: "Search customers by name or phone...",
                hintStyle: const TextStyle(color: Colors.white24),
                prefixIcon: const Icon(Icons.search, color: Colors.blueAccent),
                filled: true,
                fillColor: AppColors.cardBackground,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
          const SizedBox(width: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => _showCustomerForm(),
            icon: const Icon(Icons.person_add_alt_1, color: Colors.white),
            label: const Text("ADD NEW CUSTOMER", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerGrid() {
    return ListView.builder(
      itemCount: _filteredCustomers.length,
      itemBuilder: (context, i) {
        final c = _filteredCustomers[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppColors.cardBackground,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: AppColors.primary.withValues(alpha: 0.1),
              child: Text(c.fullName[0].toUpperCase(), style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
            ),
            title: Text(c.fullName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            subtitle: Row(
              children: [
                const Icon(Icons.phone, size: 12, color: Colors.white38),
                const SizedBox(width: 5),
                Text(c.phoneNumber ?? 'No Phone', style: const TextStyle(color: Colors.white38, fontSize: 13)),
                const SizedBox(width: 15),
                const Icon(Icons.location_on, size: 12, color: Colors.white38),
                const SizedBox(width: 5),
                Expanded(child: Text(c.address ?? 'No Address', style: const TextStyle(color: Colors.white38, fontSize: 13), overflow: TextOverflow.ellipsis)),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_note, color: Colors.blueAccent),
                  onPressed: () => _showCustomerForm(customer: c),
                  tooltip: "Edit Info",
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  onPressed: () => _handleDeleteCustomer(c),
                  tooltip: "Delete Customer",
                ),
              ],
            ),
            onTap: () => _showCustomerHistory(c),
          ),
        );
      },
    );
  }
}