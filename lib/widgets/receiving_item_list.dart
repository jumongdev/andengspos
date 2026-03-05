import 'package:flutter/material.dart';

class ReceivingItemList extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final Function(int) onIncrement;
  final Function(int) onDecrement;
  final Function(Map<String, dynamic>) onEditQty;
  final Function(int) onDelete;

  const ReceivingItemList({
    super.key,
    required this.items,
    required this.onIncrement,
    required this.onDecrement,
    required this.onEditQty,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    const surfaceSlate = Color(0xFF1E293B);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(color: surfaceSlate, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          // Table Header matching your image layout
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 15, 20, 5),
            child: Row(
              children: [
                const Expanded(flex: 3, child: Text("PRODUCT", style: TextStyle(color: Colors.white38, fontSize: 11))),
                const Expanded(child: Center(child: Text("CURRENT", style: TextStyle(color: Colors.white38, fontSize: 11)))),
                const Expanded(child: Center(child: Text("ADD", style: TextStyle(color: Colors.white38, fontSize: 11)))),
                const Expanded(child: Center(child: Text("AFTER", style: TextStyle(color: Colors.white38, fontSize: 11)))),
                const SizedBox(width: 48), // Spacer for delete button
              ],
            ),
          ),
          const Divider(color: Colors.white10),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text("Scan items to begin", style: TextStyle(color: Colors.white24)))
                : ListView.separated(
              padding: const EdgeInsets.all(10),
              itemCount: items.length,
              separatorBuilder: (context, index) => const Divider(color: Colors.white10),
              itemBuilder: (context, i) {
                final item = items[i];
                final int current = (item['stock_quantity'] ?? 0).toInt();
                final int added = (item['new_qty'] ?? 1).toInt();
                final int after = current + added; // Real-time calculation

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      // 1. Name & SKU
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                            Text(item['sku'], style: const TextStyle(color: Colors.white24, fontSize: 11)),
                          ],
                        ),
                      ),
                      // 2. Current Stock
                      Expanded(child: Center(child: Text("$current", style: const TextStyle(color: Colors.white70)))),
                      // 3. Qty to Add (Editable)
                      Expanded(
                        child: Center(
                          child: InkWell(
                            onTap: () => onEditQty(item),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(color: Colors.greenAccent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                              child: Text("+$added", style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ),
                      ),
                      // 4. Stock After
                      Expanded(child: Center(child: Text("$after", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)))),
                      // 5. Delete
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                        onPressed: () => _confirmDelete(context, i),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, int index) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text("Remove Item?", style: TextStyle(color: Colors.white)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("CANCEL")),
          TextButton(onPressed: () { onDelete(index); Navigator.pop(context); }, child: const Text("REMOVE", style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
  }
}