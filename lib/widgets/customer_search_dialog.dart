import 'package:flutter/material.dart';
import 'package:drift/drift.dart' as drift;
import '../services/local_db.dart';
import '../core/app_colors.dart';
import 'package:intl/intl.dart';

class CustomerSearchDialog extends StatefulWidget {
  final Function(Map<String, dynamic>) onCustomerSelected;
  const CustomerSearchDialog({super.key, required this.onCustomerSelected});

  @override
  State<CustomerSearchDialog> createState() => _CustomerSearchDialogState();
}

class _CustomerSearchDialogState extends State<CustomerSearchDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<LocalCustomer> _results = [];
  bool _isLoading = true;

  // Define the professional currency formatter (1,500.00)
  final NumberFormat _currencyFormatter = NumberFormat("#,##0.00", "en_US");

  @override
  void initState() {
    super.initState();
    _searchCustomers(""); // Load initial list (A-Z)
  }

  Future<void> _searchCustomers(String query) async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final queryBuilder = localDb.select(localDb.localCustomers);

      // 1. Search Logic: Filters by Name or Phone
      if (query.isNotEmpty) {
        queryBuilder.where((t) =>
        t.fullName.contains(query) |
        t.phoneNumber.contains(query)
        );
      }

      // 2. Sorting Logic: Always keep results A to Z
      queryBuilder.orderBy([
            (t) => drift.OrderingTerm(
            expression: t.fullName,
            mode: drift.OrderingMode.asc
        )
      ]);

      final data = await queryBuilder.get();

      if (mounted) {
        setState(() {
          _results = data;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Search error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 450,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                    "Select Customer",
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)
                ),
                IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white54)
                ),
              ],
            ),
            const SizedBox(height: 15),

            // Search Bar
            TextField(
              controller: _searchController,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              onChanged: _searchCustomers,
              decoration: InputDecoration(
                hintText: "Search by name or phone...",
                hintStyle: const TextStyle(color: Colors.white24),
                prefixIcon: const Icon(Icons.search, color: Colors.blueAccent),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none
                ),
              ),
            ),
            const SizedBox(height: 15),

            // Results List
            SizedBox(
              height: 400,
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                  ? const Center(
                  child: Text("No customers found.", style: TextStyle(color: Colors.white24))
              )
                  : ListView.separated(
                itemCount: _results.length,
                separatorBuilder: (context, index) => const Divider(color: Colors.white10, height: 1),
                itemBuilder: (ctx, i) {
                  final c = _results[i];
                  final bool hasBalance = (c.currentBalance) > 0;

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    title: Text(
                        c.fullName,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)
                    ),
                    subtitle: Text(
                        c.phoneNumber ?? 'No Phone',
                        style: const TextStyle(color: Colors.white38, fontSize: 12)
                    ),

                    // Display Formatted Balance (e.g., 1,500.00)
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          "₱${_currencyFormatter.format(c.currentBalance)}",
                          style: TextStyle(
                            color: hasBalance ? Colors.orangeAccent : Colors.greenAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const Text(
                          "BALANCE",
                          style: TextStyle(color: Colors.white24, fontSize: 8, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    onTap: () {
                      widget.onCustomerSelected({
                        'id': c.id,
                        'full_name': c.fullName,
                        'phone_number': c.phoneNumber,
                        'address': c.address,
                        'current_balance': c.currentBalance,
                      });
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}