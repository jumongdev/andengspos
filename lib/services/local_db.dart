import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

part 'local_db.g.dart';

// --- Tables ---

class LocalCategories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalUnits extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalProducts extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sku => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get unitId => text().nullable()();
  RealColumn get price => real()();
  RealColumn get costPrice => real().withDefault(const Constant(0.0))();
  BoolColumn get isActive => boolean().named('is_active').withDefault(const Constant(true))();
  IntColumn get safetyStock => integer().withDefault(const Constant(10))();
  IntColumn get stockQuantity => integer()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalPriceRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get productId => text()();
  IntColumn get minQuantity => integer()();
  RealColumn get unitPrice => real()();
  TextColumn get unitName => text().nullable()();
}

class LocalStaff extends Table {
  TextColumn get id => text()();
  TextColumn get fullName => text()();
  TextColumn get pin => text()();
  TextColumn get storeId => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalCustomers extends Table {
  TextColumn get id => text()();
  TextColumn get fullName => text()();
  TextColumn get phoneNumber => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  RealColumn get creditLimit => real().withDefault(const Constant(0.0))();
  RealColumn get currentBalance => real().withDefault(const Constant(0.0))();
  RealColumn get points => real().withDefault(const Constant(0.0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get storeId => text().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalPaymentChannels extends Table {
  IntColumn get id => integer()();
  TextColumn get storeId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get accountNumber => text().nullable()();
  TextColumn get accountName => text().nullable()();
  TextColumn get qrUrl => text().nullable()(); // NEW COLUMN
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalSales extends Table {
  // SYSTEM ID: This is now the UUID (Text) for Supabase Sync
  TextColumn get id => text()();

  // HUMAN ID: This is your "1241" Receipt Number for Searching/Printing
  TextColumn get invoiceNumber => text().nullable()();
  BoolColumn get isVoid => boolean().withDefault(const Constant(false))();
  TextColumn get cashierId => text()();
  TextColumn get storeId => text()();
  TextColumn get customerId => text().nullable()();
  TextColumn get paymentMethod => text().withDefault(const Constant('CASH'))();
  TextColumn get status => text().withDefault(const Constant('COMPLETED'))();
  RealColumn get totalAmount => real()();


  @JsonKey('created_at')
  TextColumn get createdAt => text()
      .withDefault(Constant(DateTime.now().toIso8601String()))
      .map(const DateTimeSerializer())();

  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalDebtPayments extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text()();
  TextColumn get storeId => text().nullable()();
  TextColumn get cashierId => text().nullable()();
  RealColumn get amountPaid => real()();
  RealColumn get newBalance => real()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalSaleItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get saleId => text()();
  TextColumn get productId => text()();
  TextColumn get productName => text()();
  IntColumn get quantity => integer()();
  RealColumn get priceAtSale => real()();
}

class LocalStockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text()();
  TextColumn get productId => text()();
  IntColumn get changeAmount => integer()();
  TextColumn get reason => text()();
  TextColumn get referenceId => text().nullable()();
  TextColumn get userId => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {id};
}

class LocalShiftReports extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => text()(); // 'X' or 'Z'
  RealColumn get totalSales => real()();
  RealColumn get totalVoid => real()();
  RealColumn get expectedCash => real()();
  RealColumn get actualCash => real()();
  RealColumn get variance => real()();
  TextColumn get cashierName => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

// --- Serializers ---

class DateTimeSerializer extends TypeConverter<DateTime, String> {
  const DateTimeSerializer();
  @override
  DateTime fromSql(String fromDb) => DateTime.tryParse(fromDb) ?? DateTime.now();
  @override
  String toSql(DateTime value) => value.toIso8601String();
}

// --- Database Class ---

@DriftDatabase(tables: [
  LocalProducts,
  LocalPriceRules,
  LocalStaff,
  LocalSales,
  LocalSaleItems,
  LocalCustomers,
  LocalCategories,
  LocalUnits,
  LocalDebtPayments,
  LocalStockMovements,
  LocalPaymentChannels,
  LocalShiftReports, // Ensure this starts with a Capital 'L'
])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 24; // Incremented for Invoice Number addition

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async => await m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 11) { /* Old migrations... */ }
      if (from < 12) await m.createTable(localCustomers);
      if (from < 13) {
        await m.createTable(localCategories);
        await m.createTable(localUnits);
        await m.addColumn(localProducts, localProducts.categoryId);
        await m.addColumn(localProducts, localProducts.unitId);
      }
      if (from < 14) await m.createTable(localDebtPayments);
      if (from < 15) {
        await m.addColumn(localSales, localSales.customerId);
        await m.addColumn(localSales, localSales.paymentMethod);
      }
      if (from < 16) await m.addColumn(localSales, localSales.status);
      if (from < 17) await m.createTable(localStockMovements);
      if (from < 18) await m.addColumn(localProducts, localProducts.isActive);
      if (from < 19) await m.addColumn(localCustomers, localCustomers.isDirty);

      // VERSION 20: Add the human-readable Invoice Number
      if (from < 20) {
        await m.addColumn(localSales, localSales.invoiceNumber);
      }
      if (from < 21) {
        await m.createTable(localPaymentChannels);
      }
      if (from < 22) {
        // This adds the new qrUrl column to your local table
        await m.addColumn(localPaymentChannels, localPaymentChannels.qrUrl);
      }
      if (from < 23) {
        await m.createTable(localShiftReports);
      }
      if (from < 24) {
        // Ensure you are using the getter from your localDb instance
        await m.addColumn(localSales, localSales.isVoid);
      }
    },
  );
}

// REPLACE your _openConnection with this:
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    // Platform.resolvedExecutable finds the path to andengspos.exe
    // .parent gets the folder the .exe is sitting in
    final executableFolder = File(Platform.resolvedExecutable).parent.path;

    // Join the folder path with your database filename
    final file = File(p.join(executableFolder, 'andengspos.db'));

    return NativeDatabase.createInBackground(file);
  });
}

final localDb = AppDatabase();