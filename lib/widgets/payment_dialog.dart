import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/app_colors.dart';
import '../services/local_db.dart';


enum PaymentMethod { cash, ewallet, bank, credit }

class PaymentDialog extends StatefulWidget {
  final double totalAmount;
  final Function(String method, String? ref, String? channel, double tendered, double change) onConfirm;

  const PaymentDialog({
    super.key,
    required this.totalAmount,
    required this.onConfirm,
  });

  @override
  State<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<PaymentDialog> {
  PaymentMethod _selectedMethod = PaymentMethod.cash;
  Map<String, dynamic>? _selectedChannel;
  List<Map<String, dynamic>> _dynamicChannels = [];

  final _cashAmountController = TextEditingController();
  final _refNumberController = TextEditingController();

  double _change = 0.0;
  bool _canConfirm = false;

  @override
  void initState() {
    super.initState();
    _cashAmountController.addListener(_validateForm);
    _refNumberController.addListener(_validateForm);
    _fetchChannels();
    _validateForm();
  }

  Future<void> _fetchChannels() async {
    final localChannels = await (localDb.select(localDb.localPaymentChannels)
      ..where((t) => t.isActive.equals(true)))
        .get();

    if (mounted) {
      setState(() {
        _dynamicChannels = localChannels.map((ch) => {
          'id': ch.id,
          'name': ch.name,
          'account_number': ch.accountNumber,
          'account_name': ch.accountName,
          'qr_url': ch.qrUrl, // CRITICAL: This was likely missing
        }).toList();

        if (_dynamicChannels.length == 1) {
          _selectedChannel = _dynamicChannels.first;
        }
      });
      _validateForm();
    }
  }

  void _validateForm() {
    bool isValid = false;
    switch (_selectedMethod) {
      case PaymentMethod.cash:
        final double amountReceived = double.tryParse(_cashAmountController.text) ?? 0.0;
        if (amountReceived >= widget.totalAmount) {
          _change = amountReceived - widget.totalAmount;
          isValid = true;
        } else {
          _change = 0.0;
          isValid = false;
        }
        break;
      case PaymentMethod.ewallet:
        isValid = _refNumberController.text.trim().isNotEmpty && _selectedChannel != null;
        break;
      case PaymentMethod.bank:
        isValid = _refNumberController.text.trim().isNotEmpty;
        break;
      case PaymentMethod.credit:
        isValid = true;
        break;
    }
    if (mounted) setState(() => _canConfirm = isValid);
  }

  void _confirm() {
    if (!_canConfirm) return;
    String method = _selectedMethod.name;
    String? ref = _refNumberController.text.trim();
    String? channel = _selectedChannel?['name'];

    double tendered = widget.totalAmount;
    double change = 0.0;

    if (_selectedMethod == PaymentMethod.cash) {
      ref = null; channel = null;
      tendered = double.tryParse(_cashAmountController.text) ?? widget.totalAmount;
      change = _change;
    } else if (_selectedMethod == PaymentMethod.bank) {
      channel = 'Bank Transfer';
    } else if (_selectedMethod == PaymentMethod.credit) {
      ref = "CREDIT"; channel = "Store Credit";
    }

    Navigator.of(context).pop();
    widget.onConfirm(method, ref, channel, tendered, change);
  }

  @override
  void dispose() {
    _cashAmountController.dispose();
    _refNumberController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.cardBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Process Payment', style: TextStyle(color: AppColors.textLight, fontWeight: FontWeight.bold)),
      content: SizedBox(
        width: 450,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTotalHeader(),
              const SizedBox(height: 20),
              _buildPaymentMethodSelector(),
              const SizedBox(height: 20),
              if (_selectedMethod == PaymentMethod.cash) _buildCashFields(),
              if (_selectedMethod == PaymentMethod.ewallet) _buildEWalletFields(),
              if (_selectedMethod == PaymentMethod.bank) _buildBankFields(),
              if (_selectedMethod == PaymentMethod.credit) _buildCreditFields(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _canConfirm ? _confirm : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            // FIX: withOpacity is deprecated, use withValues
            disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.2),
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
          ),
          child: const Text('CONFIRM SALE', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }

  Widget _buildTotalHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Total Due:', style: TextStyle(color: AppColors.textFaded)),
          Text('₱${widget.totalAmount.toStringAsFixed(2)}', style: const TextStyle(color: Colors.greenAccent, fontSize: 22, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodSelector() {
    return SegmentedButton<PaymentMethod>(
      segments: const [
        ButtonSegment(value: PaymentMethod.cash, label: Text('Cash')),
        ButtonSegment(value: PaymentMethod.ewallet, label: Text('Wallet')),
        ButtonSegment(value: PaymentMethod.bank, label: Text('Bank')),
        ButtonSegment(value: PaymentMethod.credit, label: Text('Credit')),
      ],
      selected: {_selectedMethod},
      onSelectionChanged: (val) {
        setState(() {
          _selectedMethod = val.first;
          _selectedChannel = null;
        });
        _validateForm();
      },
    );
  }

  Widget _buildCashFields() {
    return Column(
      children: [
        TextField(
          controller: _cashAmountController,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 20),
          decoration: _buildInputDecoration(label: 'Amount Received', prefix: '₱ '),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))],
        ),
        const SizedBox(height: 15),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Change:', style: TextStyle(color: AppColors.textFaded)),
            Text('₱${_change.toStringAsFixed(2)}', style: const TextStyle(color: AppColors.primary, fontSize: 20, fontWeight: FontWeight.bold)),
          ],
        ),
      ],
    );
  }

  Widget _buildEWalletFields() {
    return Column(
      children: [
        DropdownButtonFormField<Map<String, dynamic>>(
          value: _selectedChannel,
          isExpanded: true,
          dropdownColor: AppColors.cardBackground,
          style: const TextStyle(color: Colors.white),
          decoration: _buildInputDecoration(label: 'Select Wallet'),
          // Fallback if list is empty so it remains clickable for feedback
          items: _dynamicChannels.isEmpty
              ? [const DropdownMenuItem(value: null, child: Text("No Wallets Found (Syncing...)", style: TextStyle(color: Colors.redAccent)))]
              : _dynamicChannels.map((ch) {
            return DropdownMenuItem<Map<String, dynamic>>(
              value: ch,
              child: Text(ch['name'] ?? 'Unknown'),
            );
          }).toList(),
          onChanged: (val) {
            setState(() {
              _selectedChannel = val;
              _validateForm();
            });
          },
        ),
        const SizedBox(height: 15),

        // NEW: QR Code and Account Info Card
        if (_selectedChannel != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                // Shows "denice andrea domingo"
                Text(
                  _selectedChannel!['account_name'] ?? 'No Account Name',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),

                // Displays the GCash/Maya Image from your Supabase Public Bucket
                if (_selectedChannel!['qr_url'] != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      _selectedChannel!['qr_url'],
                      width: 180,
                      height: 180,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, loadingProgress) =>
                      loadingProgress == null ? child : const CircularProgressIndicator(),
                      errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.qr_code, size: 100, color: Colors.white24),
                    ),
                  )
                else
                  const Icon(Icons.qr_code_2, size: 150, color: Colors.white24),

                const SizedBox(height: 10),
                // Shows "09945662959"
                Text(
                  _selectedChannel!['account_number'] ?? 'No Account Number',
                  style: const TextStyle(color: Colors.greenAccent, fontSize: 18, letterSpacing: 1.2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
        ],

        TextField(
          controller: _refNumberController,
          style: const TextStyle(color: Colors.white),
          decoration: _buildInputDecoration(label: 'Reference Number / Txn ID'),
        ),
      ],
    );
  }

  Widget _buildBankFields() {
    return TextField(
      controller: _refNumberController,
      style: const TextStyle(color: Colors.white),
      decoration: _buildInputDecoration(label: 'Reference Number'),
    );
  }

  Widget _buildCreditFields() {
    return Container(
      padding: const EdgeInsets.all(12),
      // FIX: withOpacity is deprecated, use withValues
      decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
      child: const Text("Sale recorded as Store Credit (Debt).", style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
    );
  }

  InputDecoration _buildInputDecoration({required String label, String? prefix}) {
    return InputDecoration(
      labelText: label,
      prefixText: prefix,
      labelStyle: const TextStyle(color: AppColors.textFaded),
      enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white10)),
      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppColors.primary)),
    );
  }
}