import 'package:flutter/material.dart';
import 'package:drift/drift.dart' as drift;
import 'package:shared_preferences/shared_preferences.dart'; // RESTORED
import 'package:intl/intl.dart';
import '../../services/local_db.dart';
import '../../services/receipt_service.dart';
import '../../core/app_colors.dart';
import '../../services/session_service.dart';
import '../../widgets/top_nav_bar.dart';
import '../../services/sync_service.dart';
import 'package:uuid/uuid.dart'; // RESTORED
import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

class ReceiptHistoryPage extends StatefulWidget {
  const ReceiptHistoryPage({super.key});

  @override
  State<ReceiptHistoryPage> createState() => _ReceiptHistoryPageState();
}

class _ReceiptHistoryPageState extends State<ReceiptHistoryPage> {
  final _uuid = const Uuid();
  List<LocalSale> _sales = [];
  bool _isLoading = true;
  final int _pageSize = 50;
  int _currentPage = 0;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";
  final NumberFormat _currencyFormatter = NumberFormat("#,##0.00", "en_US");

  @override
  void initState() {
    super.initState();
    _fetchLocalTransactions();
  }

  /// FETCH: Filtered by Store ID, Search Query (Invoice Number), and Pagination
  Future<void> _fetchLocalTransactions() async {
    if (!mounted) return;

    final String? currentStoreId = SessionService.storeId;
    if (currentStoreId == null) return;

    setState(() => _isLoading = true);
    try {
      final query = localDb.select(localDb.localSales);

      // 1. Filter by Store
      query.where((t) => t.storeId.equals(currentStoreId));

      // 2. Filter by Search Query: Aligned to follow AHQ-XXXXXX
      if (_searchQuery.isNotEmpty) {
        query.where((t) => t.invoiceNumber.contains(_searchQuery.toUpperCase()));
      }

      // 3. SORT: Newest transactions first
      query.orderBy([(t) => drift.OrderingTerm(expression: t.createdAt, mode: drift.OrderingMode.desc)]);

      // 4. PAGINATION: Limit and Offset
      query.limit(_pageSize, offset: _currentPage * _pageSize);

      final results = await query.get();
      setState(() {
        _sales = results;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Fetch Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _processFullVoid(LocalSale sale) async {
    try {
      final items = await (localDb.select(localDb.localSaleItems)..where((t) => t.saleId.equals(sale.id))).get();
      if (items.isEmpty) return;

      // --- RESTORED CLOUD SYNC ---
      try {
        await Supabase.instance.client.rpc('void_sale_v2', params: {
          'p_invoice_no': sale.invoiceNumber, // AHQ-XXXXXX
          'p_is_void': true,
          'p_store_id': sale.storeId,
        });
      } catch (e) {
        debugPrint("Cloud Full Void Sync Error: $e");
      }

      await localDb.transaction(() async {
        // 1. DEBT DEDUCTION: Reduce debt balance instead of adding
        if (sale.paymentMethod == 'STORE CREDIT' && sale.customerId != null) {
          final customer = await (localDb.select(localDb.localCustomers)..where((t) => t.id.equals(sale.customerId!))).getSingle();
          await (localDb.update(localDb.localCustomers)..where((t) => t.id.equals(sale.customerId!)))
              .write(LocalCustomersCompanion(
            currentBalance: drift.Value(customer.currentBalance - sale.totalAmount),
            isDirty: const drift.Value(true),
          ));
        }

        // 2. RESET TOTALS: Set to 0.0 for accurate reports
        await (localDb.update(localDb.localSales)..where((t) => t.id.equals(sale.id)))
            .write(const LocalSalesCompanion(
          status: drift.Value('VOIDED'),
          totalAmount: drift.Value(0.0),
          isSynced: drift.Value(false),
        ));

        // 3. RETURN STOCK LOCALLY & LOG MOVEMENTS
        for (var item in items) {
          final product = await (localDb.select(localDb.localProducts)..where((t) => t.id.equals(item.productId))).getSingle();
          final int current = product.stockQuantity;
          final int added = item.quantity;
          final int after = current + added;

          await (localDb.update(localDb.localProducts)..where((t) => t.id.equals(item.productId)))
              .write(LocalProductsCompanion(stockQuantity: drift.Value(after), isDirty: const drift.Value(true)));

          await localDb.into(localDb.localStockMovements).insert(
            LocalStockMovementsCompanion.insert(
              id: _uuid.v4(),
              storeId: sale.storeId,
              productId: item.productId,
              changeAmount: added,
              reason: 'FULL_VOID',
              referenceId: drift.Value(sale.invoiceNumber),
              notes: drift.Value("Stock: $current + $added = $after (Void: ${sale.invoiceNumber})"),
              userId: drift.Value(SessionService.cashierId),
              createdAt: DateTime.now(),
            ),
          );
        }
      });

      // 4. TRIGGER CLOUD SYNC
      unawaited(SyncService.syncAll());
      _fetchLocalTransactions();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Stock Restored & Receipt Voided"), backgroundColor: Colors.red),
      );
    } catch (e) {
      debugPrint("Full Void Error: $e");
    }
  }

  /// PARTIAL VOID: Full logic restored and aligned to AHQ link
  Future<void> _saveEditedReceipt(LocalSale sale, List<LocalSaleItem> kept, List<LocalSaleItem> removed) async {
    try {
      // --- RESTORED CLOUD SYNC ---
      for (var item in removed) {
        try {
          // This signature matches the "hint" in your PGRST202 error log
          await Supabase.instance.client.rpc('void_partial_item_v1', params: {
            'p_sale_id': sale.id,        // MUST be the UUID from the sale object
            'p_product_id': item.productId,
            'p_store_id': sale.storeId,
          });
        } catch (e) {
          debugPrint("Cloud Partial Sync Error: $e");
        }
      }

      await localDb.transaction(() async {
        // Calculate total value of items being returned
        double removedTotal = removed.fold(0.0, (sum, i) => sum + (i.quantity * i.priceAtSale));

        // 1. REFUND STORE CREDIT: Aligning with void_sale_v2 logic
        if (sale.paymentMethod == 'STORE CREDIT' && sale.customerId != null && removedTotal > 0) {
          final customer = await (localDb.select(localDb.localCustomers)
            ..where((t) => t.id.equals(sale.customerId!))).getSingle();

          await (localDb.update(localDb.localCustomers)
            ..where((t) => t.id.equals(sale.customerId!)))
              .write(LocalCustomersCompanion(
            // CHANGE: Subtract removedTotal to REDUCE the customer's debt
            currentBalance: drift.Value(customer.currentBalance - removedTotal),
            isDirty: const drift.Value(true),
          ));
        }

        // 2. PROCESS REMOVED ITEMS (Local Stock & Movements)
        for (var item in removed) {
          final p = await (localDb.select(localDb.localProducts)
            ..where((t) => t.id.equals(item.productId))).getSingle();

          final int currentStock = p.stockQuantity;
          final int returnQty = item.quantity;
          final int stockAfter = currentStock + returnQty;

          // Return stock locally
          await (localDb.update(localDb.localProducts)..where((t) => t.id.equals(item.productId)))
              .write(LocalProductsCompanion(
            stockQuantity: drift.Value(stockAfter),
            isDirty: const drift.Value(true),
          ));

          // Audit Trail linked to AHQ Number
          await localDb.into(localDb.localStockMovements).insert(
            LocalStockMovementsCompanion.insert(
              id: _uuid.v4(),
              storeId: sale.storeId,
              productId: item.productId,
              changeAmount: returnQty,
              reason: 'VOID/RETURN',
              referenceId: drift.Value(sale.invoiceNumber),
              // NEW: Human-readable math description for the Audit Trail
              notes: drift.Value("Stock: $currentStock + $returnQty = $stockAfter (Return: ${sale.invoiceNumber})"),
              userId: drift.Value(SessionService.cashierId),
              createdAt: DateTime.now(),
            ),
          );

          // Delete the item from local receipt records
          await (localDb.delete(localDb.localSaleItems)..where((t) => t.id.equals(item.id))).go();
        }

        // 3. UPDATE MAIN SALE TOTAL
        double newTotal = kept.fold(0.0, (sum, i) => sum + (i.quantity * i.priceAtSale));
        await (localDb.update(localDb.localSales)..where((t) => t.id.equals(sale.id)))
            .write(LocalSalesCompanion(
          totalAmount: drift.Value(newTotal),
          isSynced: const drift.Value(false), // Triggers SyncService to call void_sale_v2
        ));
      });

      // 4. TRIGGER CLOUD SYNC
      // The SyncService will now detect isSynced = false and run your SQL
      unawaited(SyncService.syncAll());

      if (!mounted) return;
      _fetchLocalTransactions();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Partial Return Saved & Stock Updated"), backgroundColor: Colors.green),
      );
    } catch (e) {
      debugPrint("Save Error: $e");
    }
  }

  /// REPRINT: Uses SharedPreferences to pull custom branding (RESTORED)
  Future<void> _handleReprint(LocalSale sale) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String customStore = prefs.getString('receipt_store_name') ?? SessionService.storeName ?? "JUMONG POS";
      final String safeCashier = SessionService.cashierName ?? "Staff";

      // FIX: Query items using the UUID (sale.id) to match the pos_page logic
      final items = await (localDb.select(localDb.localSaleItems)
        ..where((t) => t.saleId.equals(sale.id))) // CHANGED from sale.invoiceNumber
          .get();

      if (items.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Error: No items found for this receipt in local storage."),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      // Pass the UUID to the ReceiptService so it can pull the correct data
      await ReceiptService.reprintSale(
        context,
        sale.id,
        storeName: customStore,
        cashierName: safeCashier,
      );

    } catch (e) {
      debugPrint("Reprint Error: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Print Failed: $e"), backgroundColor: Colors.red),
        );
      }
    }
  }

  /// EDITOR DIALOG: Full UI restored
  /// EDITOR DIALOG: Fixed to fetch items by UUID
  Future<void> _openReceiptEditor(LocalSale sale) async {
    // CHANGE: Query by sale.id (The System UUID)
    final originalItems = await (localDb.select(localDb.localSaleItems)
      ..where((t) => t.saleId.equals(sale.id))) // <--- Matches pos_page logic
        .get();

    if (originalItems.isEmpty) {
      debugPrint("DEBUG: No items found for sale UUID: ${sale.id}");
    }

    List<LocalSaleItem> itemsToKeep = List.from(originalItems);
    List<LocalSaleItem> itemsToRemove = [];

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.cardBackground,
            title: Text("Edit Invoice: ${sale.invoiceNumber}"),
            content: SizedBox(
              width: 450,
              child: itemsToKeep.isEmpty
                  ? const Center(child: Text("No items found.", style: TextStyle(color: Colors.white54)))
                  : ListView(
                shrinkWrap: true,
                children: itemsToKeep.map((item) => ListTile(
                  title: Text(item.productName, style: const TextStyle(color: Colors.white)),
                  subtitle: Text("${item.quantity} x ₱${item.priceAtSale.toStringAsFixed(2)}"),
                  trailing: IconButton(
                    icon: const Icon(Icons.remove_circle, color: Colors.red),
                    onPressed: () {
                      setDialogState(() {
                        itemsToKeep.remove(item);
                        itemsToRemove.add(item);
                      });
                    },
                  ),
                )).toList(),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text("CANCEL")),
              if (itemsToRemove.isNotEmpty) // Only show SAVE if changes were made
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                  onPressed: () async {
                    await _saveEditedReceipt(sale, itemsToKeep, itemsToRemove);
                    Navigator.pop(context);
                  },
                  child: const Text("SAVE CHANGES"),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/transaction-history'),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 8),
            color: Colors.black26,
            child: Row(
              children: [
                const Icon(Icons.store, color: Colors.indigoAccent, size: 14),
                const SizedBox(width: 8),
                Text("ARCHIVE: ${SessionService.storeName ?? 'Store'}", style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
          _buildHeader(),
          _buildSearchBar(),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _sales.isEmpty
                ? const Center(child: Text("No receipts found.", style: TextStyle(color: Colors.white24)))
                : _buildReceiptList(),
          ),
          _buildPagination(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(25, 20, 25, 10),
      child: const Row(
        children: [
          Icon(Icons.history, color: Colors.indigoAccent, size: 24),
          SizedBox(width: 15),
          Text("LOCAL TRANSACTION LOG", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
      child: TextField(
        controller: _searchController,
        style: const TextStyle(color: Colors.white),
        onChanged: (val) {
          setState(() { _searchQuery = val.trim(); _currentPage = 0; });
          _fetchLocalTransactions();
        },
        decoration: InputDecoration(
          hintText: "Search by AHQ Number...",
          hintStyle: const TextStyle(color: Colors.white24),
          prefixIcon: const Icon(Icons.search, color: Colors.indigoAccent),
          filled: true,
          fillColor: AppColors.cardBackground,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  Widget _buildReceiptList() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 25),
      itemCount: _sales.length,
      itemBuilder: (context, index) {
        final sale = _sales[index];
        final String displayInvoice = sale.invoiceNumber ?? "N/A"; // Display AHQ-000001 pattern

        return InkWell(
          onTap: sale.status == 'VOIDED' ? null : () => _openReceiptEditor(sale),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(color: AppColors.cardBackground, borderRadius: BorderRadius.circular(12)),
            child: ListTile(
              title: Text("₱${_currencyFormatter.format(sale.totalAmount)}", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Invoice#: $displayInvoice | ${DateFormat('MMM dd, yyyy • hh:mm a').format(sale.createdAt)}", style: const TextStyle(color: Colors.white38, fontSize: 12)),
                  if (sale.status == 'VOIDED')
                    const Padding(padding: EdgeInsets.only(top: 4), child: Text("VOIDED", style: TextStyle(color: Colors.redAccent, fontSize: 10, fontWeight: FontWeight.bold))),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(sale.isSynced ? Icons.cloud_done : Icons.cloud_off, size: 14, color: sale.isSynced ? Colors.greenAccent.withValues(alpha: 0.5) : Colors.orangeAccent),
                  const SizedBox(width: 8),
                  if (sale.status != 'VOIDED') ...[
                    IconButton(icon: const Icon(Icons.block, color: Colors.redAccent, size: 20), tooltip: "Void Entire Receipt", onPressed: () => _processFullVoid(sale)),
                    IconButton(icon: const Icon(Icons.edit, color: Colors.orangeAccent, size: 20), tooltip: "Edit/Return Items", onPressed: () => _openReceiptEditor(sale)),
                  ],
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => _handleReprint(sale),
                    icon: const Icon(Icons.print, size: 14), label: const Text("REPRINT"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.indigoAccent, padding: const EdgeInsets.symmetric(horizontal: 12)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPagination() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(icon: const Icon(Icons.chevron_left, color: Colors.white), onPressed: _currentPage == 0 ? null : () { setState(() => _currentPage--); _fetchLocalTransactions(); }),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text("Page ${_currentPage + 1}", style: const TextStyle(color: Colors.white))),
          IconButton(icon: const Icon(Icons.chevron_right, color: Colors.white), onPressed: _sales.length < _pageSize ? null : () { setState(() => _currentPage++); _fetchLocalTransactions(); }),
        ],
      ),
    );
  }
}