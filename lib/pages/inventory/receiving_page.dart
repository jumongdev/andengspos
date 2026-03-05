import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' as drift;

// Services
import '../../services/session_service.dart';
import '../../services/local_db.dart';
import '../../services/sync_service.dart';
import '../../services/receipt_service.dart';

// Core & Widgets
import '../../core/app_colors.dart';
import '../../widgets/top_nav_bar.dart';
import '../../widgets/pos_search_header.dart';
import '../../widgets/receiving_item_list.dart';
import '../../widgets/product_search_dialog.dart';

class ReceivingPage extends StatefulWidget {
  const ReceivingPage({super.key});

  @override
  State<ReceivingPage> createState() => _ReceivingPageState();
}

class _ReceivingPageState extends State<ReceivingPage> {
  final _searchController = TextEditingController();
  final _deliveryNameController = TextEditingController();
  final _drNumberController = TextEditingController();

  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _pageFocusNode = FocusNode();

  final List<Map<String, dynamic>> _receivingList = [];
  bool _isProcessing = false;
  bool _isSearching = false;
  final _uuid = const Uuid();

  String? _targetStoreId;

  @override
  void initState() {
    super.initState();
    _resolveTargetStore();
    _requestSearchFocus();
  }

  Future<void> _resolveTargetStore() async {
    if (SessionService.storeId != null) {
      setState(() => _targetStoreId = SessionService.storeId);
      return;
    }
    try {
      final supabase = Supabase.instance.client;
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) return;

      final assignment = await supabase
          .from('staff_assignments')
          .select('store_id')
          .eq('profile_id', userId)
          .maybeSingle();

      if (assignment != null && mounted) {
        setState(() => _targetStoreId = assignment['store_id']);
      }
    } catch (e) {
      debugPrint("Error resolving store: $e");
    }
  }

  void _requestSearchFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _deliveryNameController.dispose();
    _drNumberController.dispose();
    _searchFocusNode.dispose();
    _pageFocusNode.dispose();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.logicalKey == LogicalKeyboardKey.f4) {
      _performSearch(_searchController.text);
    }
    if (event.logicalKey == LogicalKeyboardKey.f12) {
      if (!_isProcessing) _submitStockAdjustment();
    }
  }

  Future<void> _performSearch(String value) async {
    int qty = 1;
    String query = value.trim();

    if (query.contains('*')) {
      final parts = query.split('*');
      qty = int.tryParse(parts[0]) ?? 1;
      query = parts.length > 1 ? parts[1].trim() : "";
    }

    if (query.isNotEmpty) {
      setState(() => _isSearching = true);
      try {
        final localProduct = await (localDb.select(localDb.localProducts)
          ..where((t) => t.sku.equals(query)))
            .getSingleOrNull();

        if (localProduct != null) {
          _addToReceivingList({
            'id': localProduct.id,
            'name': localProduct.name,
            'sku': localProduct.sku,
            'stock_quantity': localProduct.stockQuantity,
          }, qty);
          _searchController.clear();
        } else {
          _showPOSSearchDialog(qty);
        }
      } finally {
        if (mounted) setState(() => _isSearching = false);
        _searchFocusNode.requestFocus();
      }
    } else {
      _showPOSSearchDialog(qty);
    }
  }

  void _addToReceivingList(Map<String, dynamic> product, [int addQty = 1]) {
    setState(() {
      int index = _receivingList.indexWhere((item) => item['id'] == product['id']);
      if (index != -1) {
        _receivingList[index]['new_qty'] += addQty;
      } else {
        _receivingList.add({...product, 'new_qty': addQty});
      }
    });
  }

  void _showBulkEntryDialog(Map<String, dynamic> item) {
    final qtyController = TextEditingController(text: item['new_qty'].toString());
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppColors.cardBackground,
          title: Text("Set Quantity for ${item['name']}", style: const TextStyle(color: Colors.white)),
          content: TextField(
            controller: qtyController,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(filled: true, fillColor: Colors.black26),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () {
                setState(() => item['new_qty'] = int.tryParse(qtyController.text) ?? 1);
                Navigator.pop(context);
              },
              child: const Text("Update"),
            ),
          ],
        );
      },
    );
  }

  void _showAdjustmentHistory() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.background,
        title: const Row(
          children: [
            Icon(Icons.history, color: Colors.blueAccent),
            SizedBox(width: 10),
            Text("RECEIVING HISTORY", style: TextStyle(color: Colors.white)),
          ],
        ),
        content: SizedBox(
          width: 600,
          height: 500,
          child: StreamBuilder<List<LocalStockMovement>>(
            stream: (localDb.select(localDb.localStockMovements)
              ..where((t) => t.reason.equals('RECEIVE'))
              ..orderBy([(t) => drift.OrderingTerm(expression: t.createdAt, mode: drift.OrderingMode.desc)]))
                .watch(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

              final Map<String, LocalStockMovement> consolidated = {};
              for (var movement in snapshot.data!) {
                if (movement.referenceId != null && !consolidated.containsKey(movement.referenceId)) {
                  consolidated[movement.referenceId!] = movement;
                }
              }
              final batches = consolidated.values.toList();

              if (batches.isEmpty) {
                return const Center(child: Text("No records found.", style: TextStyle(color: Colors.white24)));
              }

              return ListView.separated(
                itemCount: batches.length,
                separatorBuilder: (context, index) => const Divider(color: Colors.white10),
                itemBuilder: (context, i) {
                  final batch = batches[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    leading: const CircleAvatar(
                        backgroundColor: Colors.blueGrey,
                        child: Icon(Icons.inventory, color: Colors.white, size: 18)
                    ),
                    title: Text(
                        "REF: ${batch.referenceId?.toUpperCase()}",
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)
                    ),
                    subtitle: Text(
                        "Date: ${DateFormat('MMM dd, yyyy • hh:mm a').format(batch.createdAt)}",
                        style: const TextStyle(color: Colors.white38, fontSize: 11)
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.visibility_outlined, color: Colors.white70, size: 20),
                          onPressed: () => _showBatchDetails(batch.referenceId!),
                          tooltip: "View Items",
                        ),
                        IconButton(
                          icon: const Icon(Icons.print, color: Colors.greenAccent, size: 20),
                          onPressed: () => _handleFullBatchReprint(batch.referenceId!),
                          tooltip: "Reprint Receipt",
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("CLOSE", style: TextStyle(color: Colors.white38))
          )
        ],
      ),
    );
  }

  void _showBatchDetails(String refId) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("BATCH DETAILS", style: TextStyle(color: Colors.white38, fontSize: 12)),
            Text(refId.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SizedBox(
          width: 500,
          height: 400,
          child: FutureBuilder<List<LocalStockMovement>>(
            future: (localDb.select(localDb.localStockMovements)
              ..where((t) => t.referenceId.equals(refId)))
                .get(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (!snapshot.hasData || snapshot.data!.isEmpty) {
                return const Center(child: Text("No items found in this batch.", style: TextStyle(color: Colors.white24)));
              }

              final items = snapshot.data!;
              return ListView.separated(
                itemCount: items.length,
                separatorBuilder: (context, index) => const Divider(color: Colors.white10),
                itemBuilder: (context, i) {
                  final m = items[i];
                  return FutureBuilder<LocalProduct?>(
                    future: (localDb.select(localDb.localProducts)
                      ..where((t) => t.id.equals(m.productId)))
                        .getSingleOrNull(),
                    builder: (context, prodSnapshot) {
                      final productName = prodSnapshot.data?.name ?? "Unknown Product";
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(productName, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                        subtitle: Text(m.notes ?? "Stock Adjusted", style: const TextStyle(color: Colors.white38, fontSize: 12)),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                              color: Colors.greenAccent.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4)
                          ),
                          child: Text("+${m.changeAmount}", style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("BACK", style: TextStyle(color: Colors.white38))
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.greenAccent),
            onPressed: () {
              Navigator.pop(context);
              _handleFullBatchReprint(refId);
            },
            icon: const Icon(Icons.print, color: Colors.black, size: 18),
            label: const Text("PRINT BATCH", style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );
  }

  Future<void> _handleFullBatchReprint(String refId) async {
    try {
      final movements = await (localDb.select(localDb.localStockMovements)
        ..where((t) => t.referenceId.equals(refId)))
          .get();

      if (movements.isEmpty) {
        _showSnack("No data found for this reference.", isError: true);
        return;
      }

      final List<Map<String, dynamic>> itemsForPrinter = [];

      for (var m in movements) {
        final product = await (localDb.select(localDb.localProducts)
          ..where((t) => t.id.equals(m.productId)))
            .getSingleOrNull();

        int currentStockAtTime = 0;
        if (m.notes != null) {
          final parts = m.notes!.split(' ');
          if (parts.length > 1) {
            currentStockAtTime = int.tryParse(parts[1]) ?? 0;
          }
        }

        itemsForPrinter.add({
          'name': product?.name ?? "Unknown Item",
          'stock_quantity': currentStockAtTime,
          'new_qty': m.changeAmount,
        });
      }

      await ReceiptService.printAdjustmentReport(
        reference: refId,
        supplier: "BATCH REPRINT",
        items: itemsForPrinter,
      );

      _showSnack("Reprinting Consolidated Batch: $refId");
    } catch (e) {
      _showSnack("Reprint failed: $e", isError: true);
    }
  }

  Future<void> _submitStockAdjustment() async {
    if (_receivingList.isEmpty) return;
    if (_deliveryNameController.text.trim().isEmpty || _drNumberController.text.trim().isEmpty) {
      _showSnack("Please enter Supplier and Reference Number", isError: true);
      return;
    }

    setState(() => _isProcessing = true);

    try {
      final String adjNumber = "ADJ-${DateFormat('yyyyMMdd').format(DateTime.now())}-${DateTime.now().millisecondsSinceEpoch.toString().substring(10)}";

      await localDb.transaction(() async {
        for (var item in _receivingList) {
          final int currentStock = (item['stock_quantity'] as num).toInt();
          final int addedQty = (item['new_qty'] as num).toInt();
          final int stockAfter = currentStock + addedQty;

          await (localDb.update(localDb.localProducts)
            ..where((t) => t.id.equals(item['id'].toString())))
              .write(LocalProductsCompanion(stockQuantity: drift.Value(stockAfter), isDirty: const drift.Value(true)));

          await localDb.into(localDb.localStockMovements).insert(
            LocalStockMovementsCompanion.insert(
              id: _uuid.v4(),
              storeId: _targetStoreId!,
              productId: item['id'].toString(),
              changeAmount: addedQty,
              reason: 'RECEIVE',
              referenceId: drift.Value(adjNumber),
              notes: drift.Value("Stock: $currentStock + $addedQty = $stockAfter (Ref: ${_drNumberController.text})"),
              userId: drift.Value(SessionService.cashierId),
              createdAt: DateTime.now(),
            ),
          );
        }
      });

      await SyncService.pushLocalStockToCloud();
      await SyncService.uploadStockMovements();

      await ReceiptService.printAdjustmentReport(
        reference: adjNumber,
        supplier: _deliveryNameController.text.trim(),
        items: List.from(_receivingList),
      );

      _showSnack("Adjustment Complete: Stock Updated & Report Printed");

      setState(() {
        _receivingList.clear();
        _deliveryNameController.clear();
        _drNumberController.clear();
      });
      _searchFocusNode.requestFocus();
    } catch (e) {
      _showSnack("Error processing adjustment: $e", isError: true);
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  void _showPOSSearchDialog(int qty) {
    showDialog(
      context: context,
      builder: (context) => ProductSearchDialog(
        onProductSelected: (product) {
          _addToReceivingList(product, qty);
          _searchController.clear();
          _searchFocusNode.requestFocus();
        },
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: isError ? Colors.redAccent : Colors.green,
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardListener(
      focusNode: _pageFocusNode,
      onKeyEvent: _handleKeyEvent,
      autofocus: true,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            const TopNavBar(activeRoute: '/receiving'),
            PosSearchHeader(
              controller: _searchController,
              focusNode: _searchFocusNode,
              onSubmitted: _performSearch,
              onSearchTap: () => _performSearch(_searchController.text),
              onClear: () => setState(() => _receivingList.clear()),
              hasItems: _receivingList.isNotEmpty,
              isSearching: _isSearching,
              onHistoryTap: _showAdjustmentHistory,
            ),
            Expanded(
              flex: 3,
              child: ReceivingItemList(
                items: _receivingList,
                onIncrement: (i) => setState(() => _receivingList[i]['new_qty']++),
                onDecrement: (i) => setState(() {
                  if (_receivingList[i]['new_qty'] > 1) _receivingList[i]['new_qty']--;
                  else _receivingList.removeAt(i);
                }),
                onEditQty: _showBulkEntryDialog,
                onDelete: (i) => setState(() => _receivingList.removeAt(i)),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                  color: AppColors.cardBackground,
                  border: const Border(top: BorderSide(color: Colors.white10))
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _deliveryNameController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            hintText: "Supplier Name",
                            prefixIcon: Icon(Icons.business)
                        ),
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: TextField(
                        controller: _drNumberController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            hintText: "DR / Adjustment Reference",
                            prefixIcon: Icon(Icons.numbers)
                        ),
                      ),
                    ),
                    const SizedBox(width: 15),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.greenAccent,
                          padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 20)
                      ),
                      icon: _isProcessing
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.check_circle, color: Colors.black),
                      label: Text(_isProcessing ? "PROCESSING..." : "ADJUST STOCK",
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                      onPressed: _isProcessing ? null : _submitStockAdjustment,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}