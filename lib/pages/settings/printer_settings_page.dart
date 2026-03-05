import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../services/receipt_service.dart';
import '../../core/app_colors.dart';
import '../../../widgets/top_nav_bar.dart';
import '../../../services/session_service.dart';

class PrinterSettingsPage extends StatefulWidget {
  const PrinterSettingsPage({super.key});

  @override
  State<PrinterSettingsPage> createState() => _PrinterSettingsPageState();
}

class _PrinterSettingsPageState extends State<PrinterSettingsPage> {
  List<Printer> _printers = [];
  String? _selectedPrinter;
  bool _isLoading = true;

  // Header Controllers
  final _storeNameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();

  // Footer Controllers (3 Fields)
  final _footer1Controller = TextEditingController();
  final _footer2Controller = TextEditingController();
  final _footer3Controller = TextEditingController();
  final _marginLeftController = TextEditingController();
  final _marginRightController = TextEditingController();

  String _paperSize = '80mm';

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    final printers = await Printing.listPrinters();
    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    setState(() {
      _printers = printers;
      _selectedPrinter = prefs.getString('selected_printer_name');

      // --- FIX: Change priority to Prefs -> Session -> Default ---
      String? savedStoreName = prefs.getString('receipt_store_name');
      if (savedStoreName != null && savedStoreName.isNotEmpty) {
        _storeNameController.text = savedStoreName;
      } else {
        // Fallback to Session Name if no custom branding is saved yet
        _storeNameController.text = SessionService.storeName ?? "ANDENG'S STORE";
      }

      _addressController.text = prefs.getString('receipt_address') ?? "";
      _phoneController.text = prefs.getString('receipt_phone') ?? "";

      // Footer Data (Ensuring we don't lose saved footers)
      _footer1Controller.text = prefs.getString('receipt_footer_1') ?? "THANK YOU FOR SHOPPING!";
      _footer2Controller.text = prefs.getString('receipt_footer_2') ?? "PLEASE COME AGAIN";
      _footer3Controller.text = prefs.getString('receipt_footer_3') ?? "v1.0.0-andengspos";

      _paperSize = prefs.getString('receipt_paper_size') ?? '80mm';
      _marginLeftController.text = prefs.getString('receipt_margin_left') ?? "2";
      _marginRightController.text = prefs.getString('receipt_margin_right') ?? "2";

      _isLoading = false;
    });
  }


  Future<void> _saveBranding() async {
    final prefs = await SharedPreferences.getInstance();

    // Save Header Fields
    await prefs.setString('receipt_store_name', _storeNameController.text.trim());
    await prefs.setString('receipt_address', _addressController.text.trim());
    await prefs.setString('receipt_phone', _phoneController.text.trim());

    // Save 3 Footer Fields
    await prefs.setString('receipt_footer_1', _footer1Controller.text.trim());
    await prefs.setString('receipt_footer_2', _footer2Controller.text.trim());
    await prefs.setString('receipt_footer_3', _footer3Controller.text.trim());
// Save Margin Fields
    await prefs.setString('receipt_margin_left', _marginLeftController.text.trim());
    await prefs.setString('receipt_margin_right', _marginRightController.text.trim());
    await prefs.setString('receipt_paper_size', _paperSize);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Standard Printer Settings Saved!"), backgroundColor: Colors.green),
    );
  }

  Future<void> _handleTestPrint() async {
    if (_selectedPrinter == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select a printer first!"), backgroundColor: Colors.redAccent),
      );
      return;
    }

    try {
      await ReceiptService.generateAndPrintReceipt(
        cartItems: [{
          'name': 'STANDARD TEST ITEM',
          'quantity': 1,
          'price_at_sale': 100.0,
          'line_total': 100.0,
        }],
        subtotal: 100.0,
        total: 100.0,
        paymentMethod: 'TEST',
        saleId: 'INV-0001', // Simulation of Invoice# from DB
        customerName: 'Test Customer',
        storeName: _storeNameController.text,
        cashierName: SessionService.cashierName ?? "Admin",
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Test Receipt Sent! Check INV# and Footer."), backgroundColor: Colors.blueAccent),
        );
      }
    } catch (e) {
      debugPrint("Test Print Error: $e");
    }
  }

  Future<void> _selectPrinter(Printer printer) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selected_printer_name', printer.name);

    if (!mounted) return;
    setState(() => _selectedPrinter = printer.name);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Standard Printer: ${printer.name}"), backgroundColor: Colors.green),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/settings'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Standard Printer Setup",
                      style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
                  const Text("Configure Header, Customer Search visibility, and Footer text.",
                      style: TextStyle(color: Colors.white38, fontSize: 14)),
                  const SizedBox(height: 30),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // --- COLUMN 1: HARDWARE & PAPER ---
                      Expanded(
                        flex: 1,
                        child: Column(
                          children: [
                            _buildSection("Hardware Selection", Icons.print_outlined, [
                              if (_isLoading)
                                const Center(child: CircularProgressIndicator())
                              else if (_printers.isEmpty)
                                const Text("No printers detected.", style: TextStyle(color: Colors.white24))
                              else
                                ListView.separated(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _printers.length,
                                  separatorBuilder: (c, i) => const Divider(color: Colors.white10, height: 1),
                                  itemBuilder: (context, i) {
                                    final p = _printers[i];
                                    final isSel = _selectedPrinter == p.name;
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      onTap: () => _selectPrinter(p),
                                      leading: Icon(Icons.print, color: isSel ? Colors.greenAccent : Colors.white24),
                                      title: Text(p.name, style: const TextStyle(color: Colors.white, fontSize: 14)),
                                      trailing: isSel ? const Icon(Icons.check_circle, color: Colors.greenAccent, size: 20) : null,
                                    );
                                  },
                                ),
                            ]),
                            const SizedBox(height: 20),
                            _buildSection("Paper Settings", Icons.straighten, [
                              DropdownButtonFormField<String>(
                                value: _paperSize,
                                dropdownColor: AppColors.cardBackground,
                                decoration: const InputDecoration(
                                  labelText: "Thermal Paper Width",
                                  labelStyle: TextStyle(color: Colors.white38),
                                  enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white10)),
                                ),
                                style: const TextStyle(color: Colors.white),
                                items: ['58mm', '80mm'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                                onChanged: (val) => setState(() => _paperSize = val!),
                              ),
                            ]),
                          ],
                        ),
                      ),
                      const SizedBox(width: 25),

                      // --- COLUMN 2: BRANDING (Header & Footer) ---
                      Expanded(
                        flex: 1,
                        child: _buildSection("Receipt Branding", Icons.edit_note_rounded, [
                          const Text("HEADER INFO", style: TextStyle(color: Colors.blueAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                          _buildField(_storeNameController, "Company Name"),
                          _buildField(_addressController, "Business Address"),
                          _buildField(_phoneController, "Mobile Number"),

                          const SizedBox(height: 20),
                          const Text("FOOTER FIELDS", style: TextStyle(color: Colors.blueAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                          _buildField(_footer1Controller, "Footer Line 1"),
                          _buildField(_footer2Controller, "Footer Line 2"),
                          _buildField(_footer3Controller, "Footer Line 3"),

                          const SizedBox(height: 20),
                          const Text("MARGIN SETTINGS (mm)", style: TextStyle(color: Colors.blueAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                          Row(
                            children: [
                              Expanded(child: _buildField(_marginLeftController, "Left")),
                              const SizedBox(width: 15),
                              Expanded(child: _buildField(_marginRightController, "Right")),
                            ],
                          ),

                          const SizedBox(height: 30),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blueAccent,
                                minimumSize: const Size(double.infinity, 50),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
                            ),
                            onPressed: _saveBranding,
                            child: const Text("SAVE CONFIGURATION", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Colors.white10),
                                minimumSize: const Size(double.infinity, 50),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
                            ),
                            onPressed: _handleTestPrint,
                            icon: const Icon(Icons.receipt_long, color: Colors.white54, size: 18),
                            label: const Text("PRINT TEST RECEIPT", style: TextStyle(color: Colors.white70)),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          )
        ],
      ),
    );
  }

  Widget _buildSection(String title, IconData icon, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: Colors.blueAccent, size: 20),
              const SizedBox(width: 10),
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          const Divider(color: Colors.white10, height: 30),
          ...children,
        ],
      ),
    );
  }

  Widget _buildField(TextEditingController ctrl, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: TextField(
        controller: ctrl,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white38, fontSize: 12),
          enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.white10)),
          focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.blueAccent)),
        ),
      ),
    );
  }
}