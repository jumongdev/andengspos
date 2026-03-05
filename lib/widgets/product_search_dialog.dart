import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/session_service.dart';
import '../core/app_colors.dart';
import '../services/local_db.dart';


class ProductSearchDialog extends StatefulWidget {
  final Function(Map<String, dynamic>) onProductSelected;
  const ProductSearchDialog({super.key, required this.onProductSelected});

  @override
  State<ProductSearchDialog> createState() => _ProductSearchDialogState();
}

class _ProductSearchDialogState extends State<ProductSearchDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _filtered = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      // 1. ADD FILTER: Only select products where isActive is true (1)
      final localProducts = await (localDb.select(localDb.localProducts)
        ..where((t) => t.isActive.equals(true))) // <--- ADD THIS LINE
          .get();

      if (mounted) {
        setState(() {
          _all = localProducts.map((p) => {
            'id': p.id,
            'name': p.name,
            'sku': p.sku,
            'base_price': p.price,
            'stock_quantity': p.stockQuantity,
          }).toList();

          _all.sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));

          _filtered = _all;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint("Local Search Load Error: $e");
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.cardBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      title: TextField(
        controller: _searchCtrl,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: "Search name...",
          hintStyle: const TextStyle(color: Colors.white38),
          prefixIcon: Icon(Icons.search, color: AppColors.primary),
          border: UnderlineInputBorder(
            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
          ),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
          ),
        ),
        onChanged: (val) {
          setState(() {
            _filtered = _all
                .where((p) => p['name']
                .toString()
                .toLowerCase()
                .contains(val.toLowerCase()))
                .toList();
          });
        },
      ),
      content: SizedBox(
        width: 500,
        height: 400,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _filtered.isEmpty
            ? const Center(
            child: Text("No products found",
                style: TextStyle(color: Colors.white38)))
            : ListView.separated(
          itemCount: _filtered.length,
          separatorBuilder: (context, index) =>
              Divider(color: Colors.white.withValues(alpha: 0.05)),
          itemBuilder: (context, i) {
            final p = _filtered[i];
            final int stock = p['stock_quantity'] ?? 0;

            // Status logic
            Color statusColor = stock <= 0
                ? Colors.redAccent
                : (stock <= 5 ? Colors.orangeAccent : Colors.greenAccent);

            return ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              title: Text(
                p['name'] ?? '',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                "Price: ₱${(p['base_price'] as num).toStringAsFixed(2)}",
                style: const TextStyle(
                    color: Colors.white54, fontSize: 12),
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: statusColor.withValues(alpha: 0.5),
                      width: 1),
                ),
                child: Text(
                  "Stock: $stock",
                  style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 12),
                ),
              ),
              onTap: () {
                widget.onProductSelected(p);
                Navigator.pop(context);
              },
            );
          },
        ),
      ),
    );
  }
}