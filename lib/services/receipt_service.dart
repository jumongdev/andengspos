import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'dart:developer';
import 'local_db.dart';
import 'cart_service.dart'; // Ensure CartService is imported for calculateBreakdown
import '../../services/session_service.dart';

class ReceiptService {
  static final NumberFormat _formatter = NumberFormat("#,##0.00", "en_US");

  static String _formatDateTime(DateTime date) {
    final localDate = date.toLocal();
    return DateFormat('MM/dd/yyyy h:mm a').format(localDate);
  }

  // ===========================================================================
  // ===  1. SMART REPRINT (Local-First with Cloud Fallback)  ===
  // ===========================================================================
  static Future<void> reprintSale(
      dynamic context,
      String saleId, {
        String? storeName,
        String? cashierName,
        Map<String, dynamic>? customerOverride,
      }) async {
    try {
      // 1. TRY LOCAL DATABASE FIRST
      final localSale = await (localDb.select(localDb.localSales)
        ..where((t) => t.id.equals(saleId)))
          .getSingleOrNull();

      if (localSale != null) {
        log("Reprinting from Local Database...");
        final localItems = await (localDb.select(localDb.localSaleItems)
          ..where((t) => t.saleId.equals(saleId)))
            .get();

        final List<Map<String, dynamic>> cartItemsForReceipt = localItems.map((item) {
          return {
            'name': item.productName.toUpperCase(),
            'quantity': item.quantity.toDouble(),
            'price_at_sale': item.priceAtSale,
            'line_total': item.quantity * item.priceAtSale,
            'breakdown_lines': [],
          };
        }).toList();

        await generateAndPrintReceipt(
          cartItems: cartItemsForReceipt,
          subtotal: localSale.totalAmount,
          total: localSale.totalAmount,
          paymentMethod: 'REPRINT',
          saleId: saleId,
          storeName: storeName,
          cashierName: cashierName ?? "STAFF",
          receiptDate: localSale.createdAt,
        );
        return;
      }

      // 2. FALLBACK TO SUPABASE
      log("Sale not in local DB. Searching Cloud...");
      final supabase = Supabase.instance.client;

      // Verification: Check if saleId is a valid UUID before querying cloud
      // This prevents the "invalid input syntax for type uuid" error
      final uuidRegex = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);
      if (!uuidRegex.hasMatch(saleId)) {
        throw "Invalid Sale ID format. Cloud search requires a UUID.";
      }

      final saleResponse = await supabase.from('sales').select('''
        total, tendered, change, payment_method, created_at,
        customers (full_name, address, phone_number),
        items:sale_items (
          quantity, 
          price_at_sale, 
          products(id, name, base_price, price_rules(min_quantity, unit_price, units(name)))
        )
      ''').eq('id', saleId).maybeSingle();

      if (saleResponse == null) throw "Sale not found in Local or Cloud.";

      final List itemsList = saleResponse['items'] as List;
      final customerData = saleResponse['customers'] as Map<String, dynamic>?;
      final customer = customerOverride ?? customerData;

      final List<Map<String, dynamic>> cartItemsForReceipt = itemsList.map<Map<String, dynamic>>((item) {
        final product = item['products'];
        final String productName = product?['name']?.toString().toUpperCase() ?? "ITEM";

        final Map<String, dynamic> calculationData = {
          'quantity': item['quantity'],
          'base_price': product?['base_price'] ?? item['price_at_sale'],
          'price_rules': (product?['price_rules'] as List? ?? []).map((rule) => {
            'min_quantity': rule['min_quantity'],
            'unit_price': rule['unit_price'],
            'unit_name': rule['units']?['name'] ?? 'Pack',
          }).toList(),
        };

        final breakdown = CartService.calculateBreakdown(calculationData);

        return {
          'name': productName,
          'quantity': (item['quantity'] as num).toDouble(),
          'price_at_sale': (item['price_at_sale'] as num).toDouble(),
          'line_total': (item['quantity'] as num) * (item['price_at_sale'] as num),
          'breakdown_lines': breakdown['lines'],
        };
      }).toList();

      await generateAndPrintReceipt(
        cartItems: cartItemsForReceipt,
        subtotal: (saleResponse['total'] as num).toDouble(),
        total: (saleResponse['total'] as num).toDouble(),
        tendered: (saleResponse['tendered'] as num?)?.toDouble() ?? 0.0,
        change: (saleResponse['change'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: (saleResponse['payment_method'] ?? 'REPRINT').toString().toUpperCase(),
        saleId: saleId,
        storeName: storeName,
        cashierName: cashierName ?? "STAFF",
        customerName: customer?['full_name'],
        customerAddress: customer?['address'],
        customerPhone: customer?['phone_number'],
        receiptDate: DateTime.parse(saleResponse['created_at']),
      );
    } catch (e) {
      log("Reprint Error: $e");
      rethrow;
    }
  }

  // ... [Inventory, XZ Reports, and generateAndPrintReceipt remain exactly as you provided] ...

  // ===========================================================================
  // ===  2. INVENTORY REPORT  ===
  // ===========================================================================
  static Future<void> printInventoryReport({
    required String category,
    required List<Map<String, dynamic>> items,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final String dynamicStoreName = prefs.getString('receipt_store_name') ?? "JUMONG POS";
    final double marginLeft = double.tryParse(prefs.getString('receipt_margin_left') ?? "2") ?? 2.0;
    final double marginRight = double.tryParse(prefs.getString('receipt_margin_right') ?? "2") ?? 2.0;

    final doc = pw.Document();

    // UPDATED: Use Roboto to support Unicode and special characters
    final bold = await PdfGoogleFonts.robotoBold();
    final regular = await PdfGoogleFonts.robotoRegular();

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(
          80 * PdfPageFormat.mm,
          // Dynamic height based on item count
          (60.0 + (items.length * 8.0)) * PdfPageFormat.mm,
          marginLeft: marginLeft * PdfPageFormat.mm,
          marginRight: marginRight * PdfPageFormat.mm,
          marginTop: 5 * PdfPageFormat.mm,
          marginBottom: 5 * PdfPageFormat.mm
      ),
      build: (pw.Context context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Center(child: pw.Text(dynamicStoreName.toUpperCase(), style: pw.TextStyle(font: bold, fontSize: 10))),
          pw.Center(child: pw.Text("INVENTORY REPORT", style: pw.TextStyle(font: bold, fontSize: 8))),
          pw.Center(child: pw.Text(category.toUpperCase(), style: pw.TextStyle(font: regular, fontSize: 7))),
          pw.Center(child: pw.Text(_formatDateTime(DateTime.now()), style: pw.TextStyle(font: regular, fontSize: 6))),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),

          // Header for the list
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text("ITEM NAME", style: pw.TextStyle(font: bold, fontSize: 6)),
              pw.Text("QTY", style: pw.TextStyle(font: bold, fontSize: 6)),
            ],
          ),
          pw.SizedBox(height: 2),

          ...items.map((item) {
            final String itemName = (item['name'] ?? "ITEM").toString().toUpperCase();
            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(
                    width: 50 * PdfPageFormat.mm, // Adjusted width for better spacing
                    child: pw.Text(
                        itemName,
                        style: pw.TextStyle(
                            font: regular,
                            fontSize: itemName.length > 25 ? 6.0 : 7.0
                        ),
                        softWrap: true
                    ),
                  ),
                  pw.Text(
                      (item['stock_quantity'] ?? 0).toString(),
                      style: pw.TextStyle(font: bold, fontSize: 7)
                  ),
                ],
              ),
            );
          }),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          pw.Center(child: pw.Text("END OF REPORT", style: pw.TextStyle(font: regular, fontSize: 6))),
        ],
      ),
    ));
    await _sendToPrinter(doc, "Inventory_Report");
  }

  static Future<void> printXZReport({
    required String type,
    required DateTime startTime,
    required DateTime endTime,
    required String firstInv,
    required String lastInv,
    required double totalSales,
    required double cashSales,
    required double walletSales,
    required double bankSales,
    required double creditSales,
    required double voidSales,
    required double actualCashOnHand,
    required double expectedCash,
    required double variance,
    required Map<String, double> paymentsByMethod,
    required double openingFloat,
    required int transactionCount,
    required String cashierName,
  }) async {
    // FIX 1: Re-calculate status for the Variance row
    String status = variance < 0 ? "SHORT" : (variance > 0 ? "OVER" : "BALANCED");

    // FIX 2: Load ALL matching shared preferences
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final String storeName = prefs.getString('receipt_store_name') ?? "JUMONG POS";
    final String address = prefs.getString('receipt_address') ?? "No Address Set";
    final String mobile = prefs.getString('receipt_phone') ?? "No Mobile Set";
    final double marginLeft = double.tryParse(prefs.getString('receipt_margin_left') ?? "2") ?? 2.0;
    final double marginRight = double.tryParse(prefs.getString('receipt_margin_right') ?? "2") ?? 2.0;

    final doc = pw.Document();

    // FIX 3: Use Roboto to support the Peso (₱) sign and match fonts
    final bold = await PdfGoogleFonts.robotoBold(); // Use Roboto to support Peso ₱
    final regular = await PdfGoogleFonts.robotoRegular();

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(
          80 * PdfPageFormat.mm,
          300 * PdfPageFormat.mm,
          marginLeft: marginLeft * PdfPageFormat.mm, // Dynamic Margins
          marginRight: marginRight * PdfPageFormat.mm,
          marginTop: 5 * PdfPageFormat.mm,
          marginBottom: 5 * PdfPageFormat.mm
      ),
      build: (pw.Context context) => pw.Column(
        children: [
          // Apply matching headers
          pw.Center(child: pw.Text(storeName.toUpperCase(), style: pw.TextStyle(font: bold, fontSize: 10))),
          pw.Center(child: pw.Text(address, style: pw.TextStyle(font: regular, fontSize: 7))),
          pw.Center(child: pw.Text("Mobile: $mobile", style: pw.TextStyle(font: regular, fontSize: 7))),

          pw.SizedBox(height: 5),
          pw.Center(child: pw.Text("$type REPORT", style: pw.TextStyle(font: bold, fontSize: 10))),

          // SESSION PERIOD
          pw.Center(child: pw.Text("PERIOD: ${_formatDateTime(startTime)}", style: pw.TextStyle(font: regular, fontSize: 7))),
          pw.Center(child: pw.Text("UNTIL: ${_formatDateTime(endTime)}", style: pw.TextStyle(font: regular, fontSize: 7))),

          pw.Divider(borderStyle: pw.BorderStyle.dotted),

          _pdfRow("Cashier", cashierName, regular, 8),
          _pdfRow("Transactions", transactionCount.toString(), regular, 8),

          // INVOICE RANGE
          _pdfRow("INV RANGE", "$firstInv - $lastInv", regular, 7),

          _pdfRow("TOTAL SALES", "₱ ${_formatter.format(totalSales)}", bold, 9),
          _pdfRow("TOTAL VOID", "₱ ${_formatter.format(voidSales)}", regular, 8),
          pw.SizedBox(height: 5),

          pw.Text("PAYMENT BREAKDOWN", style: pw.TextStyle(font: bold, fontSize: 8)),
          pw.Divider(height: 5, borderStyle: pw.BorderStyle.dashed),

          // Dynamic loop for MAYA, GCASH, SARIPAY, etc.
          ...paymentsByMethod.entries.map((e) => _pdfRow(
              e.key.toUpperCase(),
              "P${_formatter.format(e.value)}",
              regular,
              7
          )),

          pw.SizedBox(height: 10),

          // Accountability Box with the fixed 'status' variable
          pw.Container(
            padding: const pw.EdgeInsets.all(5),
            decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.5)),
            child: pw.Column(
              children: [
                pw.Center(child: pw.Text("CASH ACCOUNTABILITY", style: pw.TextStyle(font: bold, fontSize: 7))),
                pw.SizedBox(height: 4),
    _pdfRow("OPENING FLOAT", "₱ ${_formatter.format(openingFloat)}", regular, 8),
    _pdfRow("EXPECTED CASH", "₱ ${_formatter.format(expectedCash)}", regular, 8),
    _pdfRow("ACTUAL ON HAND", "₱ ${_formatter.format(actualCashOnHand)}", bold, 8),
                pw.Divider(height: 8),
                _pdfRow("VARIANCE ($status)", "₱ ${_formatter.format(variance)}", bold, 9),
              ],
            ),
          ),

          pw.SizedBox(height: 20),
          pw.Center(child: pw.Text("--- END OF REPORT ---", style: pw.TextStyle(font: regular, fontSize: 7))),
        ],
      ),
    ));

    await _sendToPrinter(doc, "${type}_Report");
  }

  // ===========================================================================
  // ===  4. STOCK ADJUSTMENT REPORT (Updated Column Logic)  ===
  // ===========================================================================
  static Future<void> printAdjustmentReport({
    required String reference,
    required String supplier,
    required List<Map<String, dynamic>> items,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final String dynamicStoreName = prefs.getString('receipt_store_name') ?? "JUMONG POS";
    final double marginLeft = double.tryParse(prefs.getString('receipt_margin_left') ?? "2") ?? 2.0;
    final double marginRight = double.tryParse(prefs.getString('receipt_margin_right') ?? "2") ?? 2.0;

    final doc = pw.Document();
    final bold = await PdfGoogleFonts.openSansBold();
    final regular = await PdfGoogleFonts.openSansRegular();

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(
          80 * PdfPageFormat.mm,
          (80.0 + (items.length * 12.0)) * PdfPageFormat.mm,
          marginLeft: marginLeft * PdfPageFormat.mm,
          marginRight: marginRight * PdfPageFormat.mm,
          marginTop: 5 * PdfPageFormat.mm,
          marginBottom: 5 * PdfPageFormat.mm
      ),
      build: (pw.Context context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Center(child: pw.Text(dynamicStoreName.toUpperCase(), style: pw.TextStyle(font: bold, fontSize: 10))),
          pw.Center(child: pw.Text("STOCK ADJUSTMENT REPORT", style: pw.TextStyle(font: bold, fontSize: 8))),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),

          _pdfRow("REF#:", reference.toUpperCase(), bold, 7),
          _pdfRow("DATE:", _formatDateTime(DateTime.now()), null, 7),
          _pdfRow("SUPPLIER:", supplier.toUpperCase(), null, 7),
          _pdfRow("TYPE:", "RECEIVE ITEM (ADD)", null, 7),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),

          // Header Row with better alignment
          pw.Row(
            children: [
              pw.Expanded(child: pw.Text("PRODUCT", style: pw.TextStyle(font: bold, fontSize: 6))),
              pw.SizedBox(width: 10 * PdfPageFormat.mm, child: pw.Text("CUR", textAlign: pw.TextAlign.center, style: pw.TextStyle(font: bold, fontSize: 6))),
              pw.SizedBox(width: 10 * PdfPageFormat.mm, child: pw.Text("ADD", textAlign: pw.TextAlign.center, style: pw.TextStyle(font: bold, fontSize: 6))),
              pw.SizedBox(width: 10 * PdfPageFormat.mm, child: pw.Text("AFTER", textAlign: pw.TextAlign.right, style: pw.TextStyle(font: bold, fontSize: 6))),
            ],
          ),
          pw.Divider(height: 4, thickness: 0.5),

          ...items.map((item) {
            final String itemName = (item['name'] ?? "ITEM").toString().toUpperCase();
            final int current = (item['stock_quantity'] ?? 0).toInt();
            final int added = (item['new_qty'] ?? 0).toInt();
            final int after = current + added;

            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Text(itemName, style: pw.TextStyle(fontSize: 6.5)),
                  ),
                  pw.SizedBox(
                    width: 10 * PdfPageFormat.mm,
                    child: pw.Text(current.toString(), textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 7)),
                  ),
                  pw.SizedBox(
                    width: 10 * PdfPageFormat.mm,
                    child: pw.Text("+$added", textAlign: pw.TextAlign.center, style: pw.TextStyle(font: bold, fontSize: 7)),
                  ),
                  pw.SizedBox(
                    width: 10 * PdfPageFormat.mm,
                    child: pw.Text(after.toString(), textAlign: pw.TextAlign.right, style: pw.TextStyle(font: bold, fontSize: 7)),
                  ),
                ],
              ),
            );
          }),

          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          pw.SizedBox(height: 5),
          pw.Text("CREATED BY: ${SessionService.cashierName ?? 'ADMIN'}", style: const pw.TextStyle(fontSize: 6)),
          pw.Center(child: pw.Text("END OF ADJUSTMENT REPORT", style: const pw.TextStyle(fontSize: 6))),
        ],
      ),
    ));

    await _sendToPrinter(doc, "Adjustment_Report_$reference");
  }

  // ===========================================================================
  // ===  4. CORE RECEIPT GENERATOR  ===
  // ===========================================================================
  static Future<void> generateAndPrintReceipt({
    required List<Map<String, dynamic>> cartItems,
    required double subtotal,
    required double total,
    required String paymentMethod,
    dynamic saleId,
    String? customerName,
    String? customerAddress,
    String? customerPhone,
    double tendered = 0.0,
    double change = 0.0,
    String? storeName,
    String? cashierName,
    DateTime? receiptDate,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    // 1. LOAD DYNAMIC BRANDING
    final dynamicStoreName = prefs.getString('receipt_store_name') ?? "JUMONG POS";
    final dynamicAddress = prefs.getString('receipt_address') ?? "No Address Set";
    final dynamicMobile = prefs.getString('receipt_phone') ?? "No Mobile Set";

    final footerLine1 = prefs.getString('receipt_footer_1') ?? "THANK YOU FOR SHOPPING!";
    final footerLine2 = prefs.getString('receipt_footer_2') ?? "PLEASE COME AGAIN";
    final footerLine3 = prefs.getString('receipt_footer_3') ?? "v1.0.0-andengspos";

    // 2. LOAD DYNAMIC MARGINS
    final double marginLeft = double.tryParse(prefs.getString('receipt_margin_left') ?? "2") ?? 2.0;
    final double marginRight = double.tryParse(prefs.getString('receipt_margin_right') ?? "2") ?? 2.0;

    final doc = pw.Document();
    final boldFont = await PdfGoogleFonts.robotoBold(); // FIX: Must use Roboto for Peso sign support
    final regularFont = await PdfGoogleFonts.robotoRegular();


    // 4. FIX: Use the full Human ID (AHQ-XXXXXX)
    String displayId = (saleId ?? "0000").toString();

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(
        80 * PdfPageFormat.mm,
        300 * PdfPageFormat.mm,
        marginLeft: marginLeft * PdfPageFormat.mm, // Use the dynamic variables here
        marginRight: marginRight * PdfPageFormat.mm,
      ),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // 1. DYNAMIC HEADER (Matching Style)
              pw.Center(child: pw.Text(dynamicStoreName.toUpperCase(), style: pw.TextStyle(font: boldFont, fontSize: 10))),
              pw.Center(child: pw.Text(dynamicAddress, style: pw.TextStyle(font: regularFont, fontSize: 7))),
              pw.Center(child: pw.Text("Mobile: $dynamicMobile", style: pw.TextStyle(font: regularFont, fontSize: 7))),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),

              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("INV#: ${displayId.toUpperCase()}", style: pw.TextStyle(font: boldFont, fontSize: 7)),
                  pw.Text(_formatDateTime(receiptDate ?? DateTime.now()), style: pw.TextStyle(font: regularFont, fontSize: 7)),
                ],
              ),

              if (customerName != null && customerName != "Walk-in") ...[
                pw.SizedBox(height: 5),
                pw.Text("CUSTOMER: ${customerName.toUpperCase()}", style: pw.TextStyle(font: boldFont, fontSize: 8)),
                if (customerAddress != null && customerAddress.isNotEmpty)
                  pw.Text("Addr: $customerAddress", style: const pw.TextStyle(fontSize: 7)),
                if (customerPhone != null && customerPhone.isNotEmpty)
                  pw.Text("Mob: $customerPhone", style: const pw.TextStyle(fontSize: 7)),
              ],
              pw.Divider(borderStyle: pw.BorderStyle.dashed),

              ...cartItems.map((item) {
                final String itemName = (item['name'] ?? "ITEM").toString().toUpperCase();
                final List<dynamic> breakdownLines = item['breakdown_lines'] ?? [];

                return pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.SizedBox(
                        width: 70 * PdfPageFormat.mm,
                        child: pw.Text(itemName, style: pw.TextStyle(font: boldFont, fontSize: itemName.length > 25 ? 6.0 : 7.0)),
                      ),
                      ...breakdownLines.map((line) => pw.Text("  $line", style: const pw.TextStyle(fontSize: 6.5, color: PdfColors.grey700))),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text("  Subtotal:", style: const pw.TextStyle(fontSize: 7)),
                          pw.Text("₱ ${_formatter.format(item['line_total'])}", style: pw.TextStyle(font: boldFont, fontSize: 7)),

                        ],
                      ),
                    ],
                  ),
                );
              }),

              pw.Divider(borderStyle: pw.BorderStyle.dashed),

              _pdfRow("SUBTOTAL", _formatter.format(subtotal), null, 7),
              _pdfRow("TOTAL DUE", "₱ ${_formatter.format(total)}", boldFont, 9),

              if (paymentMethod.toUpperCase() != 'CREDIT') ...[
                _pdfRow("TENDERED", _formatter.format(tendered), null, 7),
                _pdfRow("CHANGE", _formatter.format(change), boldFont, 8),
              ] else ...[
                pw.SizedBox(height: 2),
                pw.Center(child: pw.Text("*** CHARGED TO ACCOUNT ***", style: pw.TextStyle(font: boldFont, fontSize: 7))),
              ],

              pw.Divider(borderStyle: pw.BorderStyle.dashed),
              pw.Text("PAYMENT: ${paymentMethod.toUpperCase()}", style: const pw.TextStyle(fontSize: 6)),
              if (cashierName != null) pw.Text("CASHIER: ${cashierName.toUpperCase()}", style: const pw.TextStyle(fontSize: 6)),

              pw.Divider(borderStyle: pw.BorderStyle.dashed),

              pw.Center(child: pw.Text(footerLine1, style: pw.TextStyle(font: boldFont, fontSize: 7))),
              pw.Center(child: pw.Text(footerLine2, style: const pw.TextStyle(fontSize: 6))),
              pw.Center(child: pw.Text(footerLine3, style: const pw.TextStyle(fontSize: 6))),
            ],
          );
        },
      ),
    );

    await _sendToPrinter(doc, "Receipt");
  }



  static pw.Widget _pdfRow(String label, String value, pw.Font? font, double size) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          // FIX: If font is null, use regular Roboto font to support Unicode
          pw.Text(label, style: pw.TextStyle(font: font, fontSize: size)),
          pw.Text(value, style: pw.TextStyle(font: font, fontSize: size)),
        ],
      ),
    );
  }

  static Future<void> _sendToPrinter(pw.Document doc, String docName) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final printerName = prefs.getString('selected_printer_name');
      final printers = await Printing.listPrinters();
      final selected = printers.where((p) => p.name == printerName).firstOrNull;

      if (selected != null) {
        await Printing.directPrintPdf(
          printer: selected,
          onLayout: (PdfPageFormat format) async => doc.save(),
          name: docName,
        );
      } else {
        await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => doc.save(), name: docName);
      }
    } catch (e) {
      log("Print Error: $e");
    }
  }
}

