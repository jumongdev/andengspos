//pages/pos/pos_page.dart
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' as drift;
import 'package:uuid/uuid.dart';

// Services
import '../../services/cart_service.dart';
import '../../services/receipt_service.dart';
import '../../services/session_service.dart';
import '../../services/local_db.dart';
import '../../services/sync_service.dart';

// Core & Widgets
import '../../core/app_colors.dart';
import '../../widgets/payment_dialog.dart';
import '../../widgets/top_nav_bar.dart';
import '../../widgets/product_search_dialog.dart';
import '../../widgets/pos_search_header.dart';
import '../../widgets/pos_cart_section.dart';
import '../../widgets/customer_search_dialog.dart';

class PosPage extends StatefulWidget {
  const PosPage({super.key});
  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> {
  final backgroundDeep = AppColors.background;
  final TextEditingController _barcodeController = TextEditingController();
  final FocusNode _pageFocusNode = FocusNode();
  final FocusNode _barcodeFocusNode = FocusNode();
  final _uuid = const Uuid();

  bool _isLoadingSession = true;
  bool _showFlash = false;

  Future<String> _generateNextInvoiceNumber() async {
    // 1. Get the latest sale from the local database
    final latestSale = await (localDb.select(localDb.localSales)
      ..orderBy([(t) => drift.OrderingTerm(expression: t.createdAt, mode: drift.OrderingMode.desc)])
      ..limit(1))
        .getSingleOrNull();

    if (latestSale == null || latestSale.invoiceNumber == null) {
      return "AHQ-000001"; // Starting point for a fresh database
    }

    try {
      // 2. Extract the number part (e.g., '000001' from 'AHQ-000001')
      String currentNoStr = latestSale.invoiceNumber!.replaceFirst("AHQ-", "");
      int nextNo = int.parse(currentNoStr) + 1;

      // 3. Pad it back to 6 digits (e.g., 2 becomes '000002')
      return "AHQ-${nextNo.toString().padLeft(6, '0')}";
    } catch (e) {
      return "AHQ-000001"; // Fallback if format is corrupted
    }
  }

  @override
  void initState() {
    super.initState();
    _checkAndRestoreSession();
  }

  Future<void> _checkAndRestoreSession() async {
    if (SessionService.storeId != null && SessionService.cashierId != null) {
      if (mounted) setState(() => _isLoadingSession = false);
      _requestBarcodeFocus();
      return;
    }

    final session = Supabase.instance.client.auth.currentSession;
    if (session != null && !session.isExpired) {
      try {
        await SessionService.startCloudSession(0.0);
        // ADD THIS LINE TO SYNC WALLETS FOR OFFLINE USE
        await SyncService.pullPaymentChannels();

        if (mounted) setState(() => _isLoadingSession = false);
        _requestBarcodeFocus();
      } catch (e) {
        debugPrint("Session recovery failed: $e");
      }
    }

    if (mounted) Navigator.pushReplacementNamed(context, '/login');
  }

  void _triggerSuccessFlash() {
    setState(() => _showFlash = true);
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _showFlash = false);
    });
  }

  void _requestBarcodeFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _barcodeFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _pageFocusNode.dispose();
    _barcodeFocusNode.dispose();
    _barcodeController.dispose();
    super.dispose();
  }

  void _showQuantityDialog(int index, Map<String, dynamic> item) {
    final TextEditingController qtyCtrl = TextEditingController(text: item['quantity'].toString());

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog( // Renamed to dialogContext for clarity
        backgroundColor: AppColors.cardBackground,
        title: Text("Adjust Qty: ${item['name']}",
            style: const TextStyle(color: Colors.white, fontSize: 18)),
        content: TextField(
          controller: qtyCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 24),
          decoration: const InputDecoration(
            labelText: "Enter Quantity",
            labelStyle: TextStyle(color: Colors.white38),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white10)),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.blueAccent)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text("CANCEL", style: TextStyle(color: Colors.white38))
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent),
            onPressed: () async {
              final int? newQty = int.tryParse(qtyCtrl.text);
              if (newQty == null) return;

              // 1. REFRESH STOCK
              final product = await (localDb.select(localDb.localProducts)
                ..where((t) => t.id.equals(item['id'])))
                  .getSingle();

              // SAFETY: Check if the POS page is still active
              if (!mounted) return;

              // 2. VALIDATION
              if (newQty > product.stockQuantity) {
                // FIX: Use the 'context' from the State class, NOT dialogContext
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text('Error: Only ${product.stockQuantity} items in stock'),
                  backgroundColor: Colors.redAccent,
                ));
                return;
              }

              // 3. APPLY UPDATE
              setState(() {
                if (newQty <= 0) {
                  CartService.cartItems.removeAt(index);
                } else {
                  CartService.cartItems[index]['quantity'] = newQty;
                }
              });

              // Close the dialog safely
              if (Navigator.canPop(dialogContext)) {
                Navigator.pop(dialogContext);
              }
            },
            child: const Text("UPDATE", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _calculateBreakdown(Map<String, dynamic> item) {
    int qty = (item['quantity'] as num).toInt();
    double total = 0;
    List<String> lines = [];

    List rules = List.from(item['price_rules'] ?? []);
    rules.sort((a, b) => (b['min_quantity'] as num).compareTo(a['min_quantity'] as num));

    int remaining = qty;
    for (var rule in rules) {
      int minQty = (rule['min_quantity'] as num).toInt();
      double rulePrice = (rule['unit_price'] as num).toDouble();

      if (remaining >= minQty) {
        int units = remaining ~/ minQty;
        double subTotal = units * rulePrice;
        total += subTotal;
        remaining %= minQty;

        String unitName = rule['unit_name'] ?? 'Pack';
        lines.add("$units $unitName ($minQty pc) @${rulePrice.toStringAsFixed(2)}");
      }
    }

    if (remaining > 0) {
      double base = (item['base_price'] as num).toDouble();
      double subTotal = remaining * base;
      total += subTotal;
      lines.add("$remaining pc @${base.toStringAsFixed(2)}");
    }

    return {'total': total, 'lines': lines};
  }

  double _calculateGrandTotal() {
    double grandTotal = 0;
    for (var item in CartService.cartItems) {
      grandTotal += _calculateBreakdown(item)['total'];
    }
    return grandTotal;
  }

  Future<void> _onProductSelected(Map<String, dynamic> product, [int addQty = 1]) async {
    final freshProduct = await (localDb.select(localDb.localProducts)
      ..where((t) => t.id.equals(product['id'])))
        .getSingle();

    // SAFETY: BuildContext check after async
    if (!mounted) return;

    final int availableStock = freshProduct.stockQuantity;
    final cartIndex = CartService.cartItems.indexWhere((i) => i['id'] == product['id']);
    int quantityInCart = cartIndex != -1 ? CartService.cartItems[cartIndex]['quantity'] : 0;

    if (quantityInCart + addQty > availableStock) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Insufficient stock'),
          backgroundColor: Colors.redAccent));
      return;
    }

    final rules = await (localDb.select(localDb.localPriceRules)
      ..where((t) => t.productId.equals(product['id'])))
        .get();

    if (!mounted) return;

    final priceRulesData = rules.map((r) => {
      'min_quantity': r.minQuantity,
      'unit_price': r.unitPrice,
      'unit_name': r.unitName,
    }).toList();

    setState(() {
      final productWithRules = {
        ...product,
        'price_rules': priceRulesData,
      };
      CartService.addToCart(productWithRules, addQty);
      _triggerSuccessFlash();
    });

    _barcodeController.clear();
    _requestBarcodeFocus();
  }

  Future<void> _handleBarcodeSubmit(String value) async {
    final barcode = value.trim();
    if (barcode.isEmpty) return;
    _barcodeController.clear();

    int qty = 1;
    String actualBarcode = barcode;
    if (barcode.contains('*')) {
      final parts = barcode.split('*');
      if (parts.length == 2) {
        qty = int.tryParse(parts[0]) ?? 1;
        actualBarcode = parts[1].trim();
      }
    }
    await _lookupAndAddProduct(actualBarcode, qty);
  }

  Future<void> _lookupAndAddProduct(String barcode, int qty) async {
    try {
      final localProduct = await (localDb.select(localDb.localProducts)
        ..where((t) => t.sku.equals(barcode.trim()))
        ..where((t) => t.isActive.equals(true)))
          .getSingleOrNull();

      if (localProduct != null) {
        await _onProductSelected({
          'id': localProduct.id,
          'name': localProduct.name,
          'sku': localProduct.sku,
          'base_price': localProduct.price,
          'stock_quantity': localProduct.stockQuantity,
        }, qty);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Product not found or is currently inactive'),
              backgroundColor: Colors.orange));
        }
      }
    } finally {
      _requestBarcodeFocus();
    }
  }

  void _showPaymentDialog() {
    double total = _calculateGrandTotal();
    if (total <= 0) return;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => PaymentDialog(
          totalAmount: total,
          onConfirm: (method, ref, channel, tendered, change) =>
              _finalizeSale(total, method, ref, channel, tendered, change),
        ));
  }

  Future<void> _finalizeSale(double total, String method, String? ref,
      String? channel, double tendered, double change) async {

    final storeId = SessionService.storeId;
    final cashierId = SessionService.cashierId;

    // FIX: Identify specific wallet (e.g., 'GCASH') or default to method
    final String finalPaymentLabel = (channel ?? method).toUpperCase();

    if (storeId == null || cashierId == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Session Error")));
      return;
    }

    if (method == 'credit' && CartService.selectedCustomer == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("CREDIT DENIED: Please select a customer first."),
            backgroundColor: Colors.orangeAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    showDialog(context: context, barrierDismissible: false, builder: (c) => const Center(child: CircularProgressIndicator()));

    try {
      double subtotal = 0;
      for (var item in CartService.cartItems) {
        subtotal += _calculateBreakdown(item)['total'];
      }

      final String safeStoreName = SessionService.storeName ?? "JUMONG POS";
      final String safeCashierName = SessionService.cashierName ?? "Staff";
      final String safeCustomer = CartService.selectedCustomer?['full_name'] ?? "Walk-in";
      final String? customerAddress = CartService.selectedCustomer?['address'];
      final String? customerPhone = CartService.selectedCustomer?['phone_number'];
      final String? selectedCustomerId = CartService.selectedCustomer?['id'];

      final receiptItems = CartService.cartItems.map((i) {
        final breakdown = _calculateBreakdown(i);
        return {
          ...i,
          'line_total': breakdown['total'],
          'breakdown_lines': breakdown['lines'],
        };
      }).toList().cast<Map<String, dynamic>>();

      // =======================================================================
      // 1. GENERATE DUAL IDs
      // =======================================================================
      final String systemUuid = _uuid.v4(); // The primary key for system stability

      // TODO: Implement a counter to increment AHQ-000001 per sale
      final String humanInvoiceNo = await _generateNextInvoiceNumber(); // Your specific starting pattern

      // 2. CLOUD SYNC: Send the specific wallet name (GCASH/MAYA)
      await Supabase.instance.client.rpc('process_unified_sale_v3', params: {
        'p_sale_id': systemUuid,
        'p_invoice_number': humanInvoiceNo,
        'p_customer_id': CartService.selectedCustomer?['id'],
        'p_items': CartService.cartItems.map((i) => {
          'product_id': i['id'].toString().trim(),
          'quantity': i['quantity'],
          'price': i['quantity'] > 0 ? (_calculateBreakdown(i)['total'] / i['quantity']).toDouble() : 0.0,
        }).toList(),
        'p_payment_method': finalPaymentLabel,
        'p_store_id': storeId,
        'p_subtotal': subtotal.toDouble(),
        'p_total': total.toDouble(),
        'p_cashier_id': cashierId,
        'p_tendered': tendered.toDouble(),
        'p_change': change.toDouble(),
        'p_created_at': DateTime.now().toIso8601String(),
      });

      // =======================================================================
      // 3. LOCAL DB TRANSACTION
      // =======================================================================
      await localDb.transaction(() async {
        await localDb.into(localDb.localSales).insert(
          LocalSalesCompanion.insert(
            id: systemUuid,
            invoiceNumber: drift.Value(humanInvoiceNo),
            cashierId: cashierId,
            storeId: storeId,
            customerId: drift.Value(CartService.selectedCustomer?['id']),
            paymentMethod: drift.Value(finalPaymentLabel),
            totalAmount: total,
            isSynced: const drift.Value(true),
            createdAt: drift.Value(DateTime.now()),
          ),
        );

        for (var item in CartService.cartItems) {
          final breakdown = _calculateBreakdown(item);
          final int currentStock = (item['stock_quantity'] as num).toInt();
          final int soldQty = (item['quantity'] as num).toInt();
          final int newStock = currentStock - soldQty;

          await localDb.into(localDb.localSaleItems).insert(
            LocalSaleItemsCompanion.insert(
              saleId: systemUuid, // Linked via System UUID
              productId: item['id'].toString(),
              productName: item['name'] ?? 'Unknown Item',
              quantity: soldQty,
              priceAtSale: (breakdown['total'] / item['quantity']).toDouble(),
            ),
          );

          await (localDb.update(localDb.localProducts)
            ..where((t) => t.id.equals(item['id'])))
              .write(LocalProductsCompanion(stockQuantity: drift.Value(newStock)));

          await localDb.into(localDb.localStockMovements).insert(
            LocalStockMovementsCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              productId: item['id'].toString(),
              changeAmount: -soldQty,
              reason: 'SALE',
              referenceId: drift.Value(humanInvoiceNo), // Audit uses Human ID
              notes: drift.Value("Stock: $currentStock - $soldQty (Receipt: $humanInvoiceNo)"),
              userId: drift.Value(cashierId),
              createdAt: DateTime.now(),
            ),
          );
        }

        if (method == 'credit' && selectedCustomerId != null) {
          final double curBal = (CartService.selectedCustomer!['current_balance'] as num?)?.toDouble() ?? 0.0;
          await (localDb.update(localDb.localCustomers)..where((t) => t.id.equals(selectedCustomerId)))
              .write(LocalCustomersCompanion(currentBalance: drift.Value(curBal + total)));
          _syncBalanceToCloud(selectedCustomerId, total);
        }
      });

      SyncService.uploadStockMovements();

      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop(); // Close loading

      setState(() {
        CartService.clearCart();
      });
      _requestBarcodeFocus();

      // =======================================================================
      // 4. PRINTING (Uses Human ID)
      // =======================================================================
      try {
        await ReceiptService.generateAndPrintReceipt(
          cartItems: receiptItems,
          subtotal: subtotal,
          total: total,
          paymentMethod: (channel ?? method).toUpperCase(),
          saleId: humanInvoiceNo, // Print AHQ-000001 on the receipt
          customerName: safeCustomer,
          customerAddress: customerAddress,
          customerPhone: customerPhone,
          storeName: safeStoreName,
          cashierName: safeCashierName,
          tendered: tendered,
          change: change,
        );
      } catch (printError) {
        debugPrint("Receipt printing failed: $printError");
      }

    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // Close loading
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Checkout Error: $e"), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _syncBalanceToCloud(String custId, double amount) async {
    try {
      await Supabase.instance.client.rpc('increment_customer_balance', params: {
        'p_customer_id': custId,
        'p_amount': amount.toDouble(),
      });
    } catch (e) {
      debugPrint("Cloud balance sync failed: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingSession) {
      return const Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: CircularProgressIndicator())
      );
    }

    return Focus(
      focusNode: _pageFocusNode,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;

        if (event.logicalKey == LogicalKeyboardKey.f4) {
          _showSearchByNameDialog();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.f12) {
          _showPaymentDialog();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: _requestBarcodeFocus,
        child: Scaffold(
          backgroundColor: backgroundDeep,
          body: Column(
            children: [
              const TopNavBar(activeRoute: '/'),
              PosSearchHeader(
                controller: _barcodeController,
                focusNode: _barcodeFocusNode,
                onSubmitted: _handleBarcodeSubmit,
                onSearchChanged: (val) {},
                onSearchTap: _showSearchByNameDialog,
                onClear: () => setState(() => CartService.clearCart()),
                hasItems: CartService.cartItems.isNotEmpty,
                searchResults: const [],
                onResultSelected: (_) {},
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 8),
                color: Colors.black.withValues(alpha: 0.1),
                child: Row(
                  children: [
                    Icon(Icons.person, color: CartService.selectedCustomer != null ? Colors.greenAccent : Colors.white24),
                    const SizedBox(width: 8),
                    Text(CartService.selectedCustomer?['full_name'] ?? "Walk-in Customer",
                        style: const TextStyle(color: Colors.white70)),
                    const Spacer(),
                    TextButton(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (c) => CustomerSearchDialog(
                                onCustomerSelected: (cust) => setState(() {
                                  CartService.selectedCustomer = cust;
                                })
                            ),
                          );
                        },
                        child: const Text("Select Customer")),
                    if (CartService.selectedCustomer != null)
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.redAccent, size: 16),
                        onPressed: () => setState(() => CartService.selectedCustomer = null),
                      )
                  ],
                ),
              ),
              Expanded(
                child: PosCartSection(
                  items: CartService.cartItems,
                  isFlashing: _showFlash,
                  calculateBreakdown: _calculateBreakdown,
                  onQuantityTap: (index, item) => _showQuantityDialog(index, item),
                  onRemove: (i) => setState(() => CartService.cartItems.removeAt(i)),
                  onIncrement: (item) async {
                    final p = await (localDb.select(localDb.localProducts)
                      ..where((t) => t.id.equals(item['id'])))
                        .getSingle();

                    // SAFETY: BuildContext check after async
                    if (!mounted) return;

                    if (item['quantity'] + 1 > p.stockQuantity) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text('Insufficient Stock: Only ${p.stockQuantity} remaining'),
                        backgroundColor: Colors.redAccent,
                      ));
                      return;
                    }
                    _onProductSelected(item, 1);
                  },

                  onDecrement: (i, item) => setState(() {
                    if (item['quantity'] > 1) {
                      item['quantity']--;
                    } else {
                      CartService.cartItems.removeAt(i);
                    }
                  }),
                  grandTotal: _calculateGrandTotal(),
                  onCharge: _showPaymentDialog,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSearchByNameDialog() {
    showDialog(context: context, builder: (context) => ProductSearchDialog(onProductSelected: (p) => _onProductSelected(p, 1)));
  }
}