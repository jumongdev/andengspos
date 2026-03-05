import 'package:flutter/material.dart';

class ReceivingSidebar extends StatelessWidget {
  final TextEditingController deliveryController;
  final TextEditingController drController;

  // ADDED FOCUS NODES
  final FocusNode deliveryFocusNode;
  final FocusNode drFocusNode;

  final int uniqueItems;
  final int totalQty;
  final bool isProcessing;
  final VoidCallback onSubmit;

  const ReceivingSidebar({
    super.key,
    required this.deliveryController,
    required this.drController,
    // REQUIRE THEM HERE
    required this.deliveryFocusNode,
    required this.drFocusNode,
    required this.uniqueItems,
    required this.totalQty,
    required this.isProcessing,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    const surfaceSlate = Color(0xFF1E293B);
    const primaryIndigo = Color(0xFF6366F1);

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 20, 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: surfaceSlate, borderRadius: BorderRadius.circular(16)),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("DELIVERY INFO", style: TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1)),
            const SizedBox(height: 15),
            // PASS THE FOCUS NODE
            _buildField(deliveryController, deliveryFocusNode, "Who Delivered?", Icons.person_outline),
            const SizedBox(height: 15),
            // PASS THE FOCUS NODE
            _buildField(drController, drFocusNode, "DR / Invoice #", Icons.receipt_long_outlined),
            const SizedBox(height: 30),
            const Divider(color: Colors.white10),
            const SizedBox(height: 10),
            _row("Unique Items", "$uniqueItems"),
            _row("Total Quantity", "$totalQty"),
            const SizedBox(height: 25),
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: isProcessing ? null : onSubmit,
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryIndigo,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                child: isProcessing
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Text("F12 SUBMIT REQUEST", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, letterSpacing: 1)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ADDED FocusNode TO THE HELPER ARGUMENTS
  Widget _buildField(TextEditingController controller, FocusNode focusNode, String hint, IconData icon) {
    return TextField(
      controller: controller,
      focusNode: focusNode, // APPLY THE FOCUS NODE HERE
      style: const TextStyle(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white24, fontSize: 13),
        prefixIcon: Icon(icon, color: Colors.white24, size: 18),
        filled: true,
        fillColor: Colors.black26,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 13)),
          Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }
}