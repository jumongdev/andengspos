import 'package:flutter/material.dart';
import '../core/app_colors.dart';

class ReceivingSearchHeader extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final Function(String) onChanged;
  final List<Map<String, dynamic>> searchResults;
  final Function(Map<String, dynamic>) onProductSelected;
  final VoidCallback onHistoryTap;
  final bool isSearching;

  const ReceivingSearchHeader({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.searchResults,
    required this.onProductSelected,
    required this.onHistoryTap,
    required this.isSearching,
  });

  @override
  Widget build(BuildContext context) {
    const surfaceSlate = Color(0xFF1E293B);
    const primaryIndigo = Color(0xFF6366F1);

    return Padding(
      padding: const EdgeInsets.all(25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("STOCK RECEIVING",
                  style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
              ElevatedButton.icon(
                onPressed: onHistoryTap,
                icon: const Icon(Icons.history, size: 18),
                label: const Text("View Status / History"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: surfaceSlate,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Stack(
            children: [
              TextField(
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: "Scan or Search Item...",
                  hintStyle: const TextStyle(color: Colors.white24),
                  prefixIcon: const Icon(Icons.search, color: primaryIndigo),
                  suffixIcon: isSearching
                      ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))
                      : null,
                  filled: true,
                  fillColor: surfaceSlate,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
              if (searchResults.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 60),
                  constraints: const BoxConstraints(maxHeight: 300),
                  decoration: BoxDecoration(
                      color: surfaceSlate,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)]),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: searchResults.length,
                    itemBuilder: (context, i) {
                      final p = searchResults[i];
                      return ListTile(
                        title: Text(p['name'], style: const TextStyle(color: Colors.white)),
                        subtitle: Text("SKU: ${p['sku']}", style: const TextStyle(color: Colors.white24, fontSize: 11)),
                        onTap: () => onProductSelected(p),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}