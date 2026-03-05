import 'package:flutter/material.dart';
import '../core/app_colors.dart';

class PosSearchHeader extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final Function(String) onSubmitted;
  final VoidCallback onSearchTap;
  final VoidCallback onClear;
  final bool hasItems;

  final List<Map<String, dynamic>>? searchResults;
  final Function(Map<String, dynamic>)? onResultSelected;
  final Function(String)? onSearchChanged;
  final bool isSearching;
  final String hintText;

  // NEW: Callback for the History Dialog
  final VoidCallback? onHistoryTap;

  const PosSearchHeader({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    required this.onSearchTap,
    required this.onClear,
    required this.hasItems,
    this.searchResults,
    this.onResultSelected,
    this.onSearchChanged,
    this.isSearching = false,
    this.hintText = "SCAN BARCODE HERE...",
    this.onHistoryTap, // NEW
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 15, 20, 5),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  autofocus: true,
                  onSubmitted: (value) {
                    onSubmitted(value);
                    controller.clear();
                  },
                  onChanged: onSearchChanged,
                  textInputAction: TextInputAction.none,
                  style: const TextStyle(color: Colors.white, fontSize: 20),
                  decoration: InputDecoration(
                    hintText: hintText,
                    prefixIcon: Icon(Icons.qr_code_scanner, color: AppColors.primary),
                    suffixIcon: isSearching
                        ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(strokeWidth: 2)
                    )
                        : null,
                    filled: true,
                    fillColor: AppColors.cardBackground,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 15),

              // NEW: History Button
              if (onHistoryTap != null)
                Container(
                  margin: const EdgeInsets.only(right: 10),
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.blueAccent, width: 1),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: onHistoryTap,
                    icon: const Icon(Icons.history, color: Colors.blueAccent, size: 20),
                    label: const Text("HISTORY", style: TextStyle(color: Colors.blueAccent, fontSize: 13)),
                  ),
                ),

              if (hasItems)
                IconButton(
                  onPressed: onClear,
                  icon: const Icon(Icons.delete_sweep, color: Colors.orangeAccent),
                  tooltip: "Clear List",
                ),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.cardBackground,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onSearchTap,
                  icon: const Icon(Icons.search, color: Colors.orangeAccent, size: 20),
                  label: const Text("F4 SEARCH", style: TextStyle(color: Colors.white, fontSize: 13)),
                ),
              )
            ],
          ),

          // Dropdown for Local Search Results
          if (searchResults != null && searchResults!.isNotEmpty)
            Positioned(
              top: 55,
              left: 0,
              right: 220, // Adjusted to prevent overlap with new buttons
              child: Material(
                elevation: 10,
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 400),
                  decoration: BoxDecoration(
                    color: AppColors.cardBackground,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.8),
                          blurRadius: 15,
                          spreadRadius: 2
                      )
                    ],
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    itemCount: searchResults!.length,
                    separatorBuilder: (context, index) => const Divider(color: Colors.white10, height: 1),
                    itemBuilder: (context, i) {
                      final p = searchResults![i];
                      final int stock = (p['stock_quantity'] as num? ?? 0).toInt();
                      final Color statusColor = stock <= 0
                          ? Colors.redAccent
                          : (stock <= 5 ? Colors.orangeAccent : Colors.greenAccent);

                      return ListTile(
                        leading: Icon(Icons.inventory_2_outlined, color: statusColor, size: 20),
                        title: Text(
                            p['name'] ?? '',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500)
                        ),
                        subtitle: Text(
                            "SKU: ${p['sku']}",
                            style: const TextStyle(color: Colors.white24, fontSize: 11)
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                                "$stock",
                                style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 15)
                            ),
                            Text(
                                "STOCK",
                                style: TextStyle(
                                    color: statusColor.withValues(alpha: 0.5),
                                    fontSize: 8
                                )
                            ),
                          ],
                        ),
                        onTap: () {
                          onResultSelected?.call(p);
                          controller.clear();
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}