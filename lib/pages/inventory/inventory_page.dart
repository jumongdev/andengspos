import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../services/session_service.dart';
import '../../../services/receipt_service.dart';
import '../../core/app_colors.dart';
import '../../../widgets/top_nav_bar.dart';
import 'package:intl/intl.dart';
import '../../../services/sync_service.dart';
import '../../../services/local_db.dart';
import 'package:drift/drift.dart' as drift;

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  final TextEditingController _searchController = TextEditingController();
  final _supabase = Supabase.instance.client;
  final NumberFormat _currencyFormatter = NumberFormat("#,##0.00", "en_US");

  List<Map<String, dynamic>> _products = [];
  bool _isLoading = true;
  bool _isLoadingFilters = true;

  double _totalInvestment = 0;
  double _totalProfit = 0;

  String _searchQuery = "";
  String? _selectedCategoryId;
  String? _selectedSupplierId;
  String _stockStatus = "All";

  List<Map<String, dynamic>> _categoriesData = [];
  List<Map<String, dynamic>> _suppliersData = [];

  final int _pageSize = 50;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _loadAllData();
  }

  Future<void> _loadAllData() async {
    await _fetchFilterData();
    await _fetchProducts();
  }

  Future<void> _fetchFilterData() async {
    if (!mounted) return;
    setState(() => _isLoadingFilters = true);
    try {
      final catResponse = await _supabase.from('categories').select('id, name').order('name');
      final supResponse = await _supabase.from('payees').select('id, name').order('name');

      if (mounted) {
        setState(() {
          _categoriesData = List<Map<String, dynamic>>.from(catResponse);
          _suppliersData = List<Map<String, dynamic>>.from(supResponse);
          _isLoadingFilters = false;
        });
      }
    } catch (e) {
      debugPrint("Error fetching filter data: $e");
      if (mounted) {
        setState(() => _isLoadingFilters = false);
      }
    }
  }

  void _showStockHistory(Map<String, dynamic> product) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("STOCK AUDIT TRAIL", style: TextStyle(color: Colors.white38, fontSize: 12)),
            Text(product['name'], style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SizedBox(
          width: 550,
          height: 600,
          child: StreamBuilder<List<LocalStockMovement>>(
            stream: (localDb.select(localDb.localStockMovements)
              ..where((t) => t.productId.equals(product['id'].toString()))
              ..orderBy([(t) => drift.OrderingTerm(expression: t.createdAt, mode: drift.OrderingMode.desc)]))
                .watch(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (!snapshot.hasData || snapshot.data!.isEmpty) return const Center(child: Text("No history logs found.", style: TextStyle(color: Colors.white24)));

              final movements = snapshot.data!;
              return ListView.separated(
                itemCount: movements.length,
                separatorBuilder: (context, index) => Divider(color: Colors.white.withValues(alpha: 0.05)),
                itemBuilder: (context, i) {
                  final m = movements[i];
                  final bool isAddition = m.changeAmount > 0;

                  // 1. SAFE SUBSTRING: Check length before cutting the ID
                  String refLabel = "Manual";
                  if (m.referenceId != null) {
                    final String rawRef = m.referenceId!.toUpperCase();
                    // Only cut if the string is 8 characters or longer
                    final String displayRef = rawRef.length >= 8
                        ? rawRef.substring(0, 8)
                        : rawRef;
                    refLabel = "Ref: #$displayRef";
                  }

                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: isAddition ? Colors.green.withValues(alpha: 0.1) : Colors.red.withValues(alpha: 0.1),
                      child: Icon(
                        isAddition ? Icons.add : Icons.remove,
                        color: isAddition ? Colors.greenAccent : Colors.redAccent,
                        size: 18,
                      ),
                    ),
                    title: Text(
                      m.notes ?? "${m.reason} (${m.changeAmount})",
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(refLabel, style: const TextStyle(color: Colors.orangeAccent, fontSize: 11)),
                        Text(DateFormat('MMM dd, yyyy • hh:mm a').format(m.createdAt),
                            style: const TextStyle(color: Colors.white24, fontSize: 10)),
                      ],
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(4)
                      ),
                      child: Text(
                          m.reason,
                          style: TextStyle(
                              color: m.reason == 'SALE' ? Colors.blueAccent : Colors.greenAccent,
                              fontSize: 9,
                              fontWeight: FontWeight.bold
                          )
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("CLOSE", style: TextStyle(color: Colors.white38))),
        ],
      ),
    );
  }

  void _handlePrintReport() async {
    String selectedFilter = "ALL ITEMS";
    if (_selectedCategoryId != null) {
      final cat = _categoriesData.firstWhere((c) => c['id'].toString() == _selectedCategoryId, orElse: () => {'name': 'Unknown Category'});
      selectedFilter = "CATEGORY: ${cat['name']}";
    } else if (_selectedSupplierId != null) {
      final sup = _suppliersData.firstWhere((s) => s['id'].toString() == _selectedSupplierId, orElse: () => {'name': 'Unknown Supplier'});
      selectedFilter = "SUPPLIER: ${sup['name']}";
    }
    await ReceiptService.printInventoryReport(category: selectedFilter, items: _products);
  }

  Future<void> _calculateFullMetrics() async {
    final String? storeId = SessionService.storeId;
    if (storeId == null) return;
    try {
      var query = _supabase.from('inventory').select('stock_quantity, products!inner(base_price, cost_price, category_id, payee_id, name, sku)').eq('store_id', storeId);
      if (_searchQuery.isNotEmpty) {
        query = query.or('name.ilike.%$_searchQuery%,sku.ilike.%$_searchQuery%', referencedTable: 'products');
      }
      if (_selectedCategoryId != null) {
        query = query.eq('products.category_id', _selectedCategoryId!);
      }
      if (_selectedSupplierId != null) {
        query = query.eq('products.payee_id', int.parse(_selectedSupplierId!));
      }
      if (_stockStatus == "Low Stock") {
        query = query.lte('stock_quantity', 5).gt('stock_quantity', 0);
      } else if (_stockStatus == "Out of Stock") {
        query = query.lte('stock_quantity', 0);
      }
      final response = await query;
      double investment = 0; double profit = 0;
      for (var item in response) {
        final product = item['products'];
        final int stock = (item['stock_quantity'] as num?)?.toInt() ?? 0;
        final double cost = (product['cost_price'] as num?)?.toDouble() ?? 0.0;
        final double price = (product['base_price'] as num?)?.toDouble() ?? 0.0;
        if (stock > 0) {
          investment += (cost * stock);
          profit += ((price - cost) * stock);
        }
      }
      if (mounted) {
        setState(() { _totalInvestment = investment; _totalProfit = profit; });
      }
    } catch (e) {
      debugPrint("Full Metrics Error: $e");
    }
  }

  Future<void> _fetchProducts() async {
    final String? storeId = SessionService.storeId;
    if (storeId == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    setState(() => _isLoading = true);
    try {
      _calculateFullMetrics();
      dynamic query = _supabase.from('inventory').select('stock_quantity, products!inner(*, units(name), payees(name), categories(name))').eq('store_id', storeId);
      if (_searchQuery.isNotEmpty) {
        query = query.or('name.ilike.%$_searchQuery%,sku.ilike.%$_searchQuery%', referencedTable: 'products');
      }
      if (_selectedCategoryId != null) {
        query = query.eq('products.category_id', _selectedCategoryId!);
      }
      if (_selectedSupplierId != null) {
        query = query.eq('products.payee_id', int.parse(_selectedSupplierId!));
      }
      if (_stockStatus == "Low Stock") {
        query = query.lte('stock_quantity', 5).gt('stock_quantity', 0);
      } else if (_stockStatus == "Out of Stock") {
        query = query.lte('stock_quantity', 0);
      }
      if (_stockStatus == "All") {
        query = query.order('stock_quantity', ascending: true);
      } else {
        query = query.order('name', ascending: true, referencedTable: 'products');
      }
      final int from = _currentPage * _pageSize;
      final int to = from + _pageSize - 1;
      final response = await query.range(from, to);
      final List<Map<String, dynamic>> flattened = [];
      for (var item in response) {
        final product = Map<String, dynamic>.from(item['products']);
        product['stock_quantity'] = item['stock_quantity'];
        flattened.add(product);
      }
      if (mounted) {
        setState(() { _products = flattened; _isLoading = false; });
      }
    } catch (e) {
      debugPrint("Error fetching products: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _resetAndFetch() {
    setState(() => _currentPage = 0);
    _fetchProducts();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/inventory'),
          _buildStockSummaryTabs(),
          _buildFiltersSection(),
          Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 8),
              color: Colors.black26,
              child: Row(
                  children: [
                    const Icon(Icons.storefront, color: Colors.orangeAccent, size: 14),
                    const SizedBox(width: 8),
                    Text("STORE: ${SessionService.storeName ?? 'N/A'}", style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Text("CASHIER: ${SessionService.cashierName ?? 'N/A'}", style: const TextStyle(color: Colors.white38, fontSize: 10))
                  ]
              )
          ),
          Expanded(child: _isLoading ? const Center(child: CircularProgressIndicator()) : _products.isEmpty ? const Center(child: Text("No items found.", style: TextStyle(color: Colors.white24))) : _buildProductListView()),
          _buildPaginationFooter(),
        ],
      ),
    );
  }

  Widget _buildStockSummaryTabs() {
    return Padding(
        padding: const EdgeInsets.fromLTRB(25, 20, 25, 10),
        child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
                children: [
                  _statusTab("All Items", "All", Icons.inventory_2, AppColors.primary),
                  const SizedBox(width: 8),
                  _statusTab("Near Out", "Low Stock", Icons.warning_amber_rounded, Colors.orangeAccent),
                  const SizedBox(width: 8),
                  _statusTab("Out of Stock", "Out of Stock", Icons.error_outline, Colors.redAccent),
                  const SizedBox(width: 20),
                  _buildMetricCard("INVESTMENT", _totalInvestment, Colors.blueAccent),
                  const SizedBox(width: 12),
                  _buildMetricCard("PROFIT", _totalProfit, Colors.greenAccent),
                  const SizedBox(width: 24),
                  ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.indigoAccent.withValues(alpha: 0.1), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
                      icon: const Icon(Icons.sync, color: Colors.indigoAccent, size: 18),
                      label: const Text("SYNC NOW", style: TextStyle(color: Colors.indigoAccent)),
                      onPressed: () => SyncService.syncAll()
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.green.withValues(alpha: 0.1), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
                      icon: const Icon(Icons.print, color: Colors.greenAccent, size: 18),
                      label: const Text("PRINT REPORT", style: TextStyle(color: Colors.greenAccent)),
                      onPressed: _handlePrintReport
                  )
                ]
            )
        )
    );
  }

  Widget _buildMetricCard(String label, double value, Color color) {
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withValues(alpha: 0.2))),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Colors.white38, fontSize: 9)),
              Text("₱${_currencyFormatter.format(value)}", style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold))
            ]
        )
    );
  }

  Widget _statusTab(String label, String value, IconData icon, Color color) {
    bool isSel = _stockStatus == value;
    return GestureDetector(
        onTap: () {
          if (_stockStatus != value) {
            setState(() => _stockStatus = value);
            _resetAndFetch();
          }
        },
        child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(color: isSel ? color.withValues(alpha: 0.2) : Colors.transparent, borderRadius: BorderRadius.circular(10), border: Border.all(color: isSel ? color : Colors.white10)),
            child: Row(
                children: [
                  Icon(icon, size: 16, color: isSel ? color : Colors.white38),
                  const SizedBox(width: 8),
                  Text(label, style: TextStyle(color: isSel ? color : Colors.white38, fontWeight: FontWeight.bold, fontSize: 13))
                ]
            )
        )
    );
  }

  Widget _buildFiltersSection() {
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
        child: Row(
            children: [
              Expanded(
                  flex: 3,
                  child: TextField(
                      controller: _searchController,
                      onChanged: (val) {
                        setState(() => _searchQuery = val.trim());
                        _resetAndFetch();
                      },
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(hintText: "Search name or SKU...", prefixIcon: const Icon(Icons.search, color: Colors.white24), fillColor: AppColors.cardBackground, filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(vertical: 0))
                  )
              ),
              const SizedBox(width: 15),
              Expanded(child: _buildCategoryDropdown()),
              const SizedBox(width: 15),
              Expanded(child: _buildSupplierDropdown())
            ]
        )
    );
  }

  Widget _buildCategoryDropdown() {
    final List<DropdownMenuItem<String?>> items = [const DropdownMenuItem(value: null, child: Text("All Categories"))];
    items.addAll(_categoriesData.map((c) => DropdownMenuItem(value: c['id'].toString(), child: Text(c['name'] ?? "Unnamed"))));
    return _styledDropdown(_selectedCategoryId, items, (v) { setState(() => _selectedCategoryId = v); _resetAndFetch(); });
  }

  Widget _buildSupplierDropdown() {
    final List<DropdownMenuItem<String?>> items = [const DropdownMenuItem(value: null, child: Text("All Suppliers"))];
    items.addAll(_suppliersData.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text(s['name'] ?? "Unnamed"))));
    return _styledDropdown(_selectedSupplierId, items, (v) { setState(() => _selectedSupplierId = v); _resetAndFetch(); });
  }

  Widget _styledDropdown(String? value, List<DropdownMenuItem<String?>> items, Function(String?) onChanged) {
    return Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: AppColors.cardBackground, borderRadius: BorderRadius.circular(10)),
        child: _isLoadingFilters ? const Center(child: SizedBox(height: 15, width: 15, child: CircularProgressIndicator(strokeWidth: 2))) : DropdownButtonHideUnderline(child: DropdownButton<String?>(value: value, isExpanded: true, dropdownColor: AppColors.cardBackground, style: const TextStyle(color: Colors.white, fontSize: 13), items: items, onChanged: (v) { FocusScope.of(context).unfocus(); onChanged(v); }))
    );
  }

  Widget _buildProductListView() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
      itemCount: _products.length,
      itemBuilder: (context, index) {
        final p = _products[index];
        final double price = (p['base_price'] as num?)?.toDouble() ?? 0.0;
        final int stock = (p['stock_quantity'] as num?)?.toInt() ?? 0;
        Color statusColor = stock <= 0 ? Colors.redAccent : (stock <= 5 ? Colors.orangeAccent : Colors.greenAccent);
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.cardBackground, borderRadius: BorderRadius.circular(12), border: Border.all(color: statusColor.withValues(alpha: 0.1))),
          child: Row(
              children: [
                CircleAvatar(backgroundColor: statusColor.withValues(alpha: 0.1), child: Icon(Icons.inventory_2, color: statusColor, size: 20)),
                const SizedBox(width: 16),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p['name'] ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)), Text("${p['categories']?['name'] ?? 'General'} • ${p['payees']?['name'] ?? 'N/A'}", style: const TextStyle(color: Colors.white38, fontSize: 12))])),
                IconButton(
                  icon: const Icon(Icons.history, color: Colors.blueAccent, size: 20),
                  onPressed: () => _showStockHistory(p),
                  tooltip: "Stock Audit Trail",
                ),
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text("₱${_currencyFormatter.format(price)}", style: const TextStyle(color: Colors.white70, fontSize: 14)), Text("$stock ${p['units']?['name'] ?? 'pcs'}", style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 20))])
              ]
          ),
        );
      },
    );
  }

  Widget _buildPaginationFooter() {
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 15),
        color: AppColors.cardBackground,
        child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Page ${_currentPage + 1}", style: const TextStyle(color: Colors.white38)),
              Row(
                  children: [
                    IconButton(icon: const Icon(Icons.chevron_left, color: Colors.white), onPressed: _currentPage > 0 ? () { setState(() => _currentPage--); _fetchProducts(); } : null),
                    IconButton(icon: const Icon(Icons.chevron_right, color: Colors.white), onPressed: _products.length < _pageSize ? null : () { setState(() => _currentPage++); _fetchProducts(); })
                  ]
              )
            ]
        )
    );
  }
}