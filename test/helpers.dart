import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:money_tracker/data/database.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/services/app_lock.dart';
import 'package:money_tracker/services/pro.dart';
import 'package:money_tracker/services/secrets.dart';
import 'package:money_tracker/state/app_state.dart';
import 'package:money_tracker/utils/money.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The fixed "now" used by tests: Tuesday 15 Dec 2026, 10 AM local.
final DateTime testNow = DateTime(2026, 12, 15, 10);

void useTestClock([DateTime? at]) {
  final t = at ?? testNow;
  clock = () => t;
}

/// sqflite via ffi without an isolate, so it also works inside testWidgets.
DatabaseFactory get testDbFactory {
  sqfliteFfiInit();
  return databaseFactoryFfiNoIsolate;
}

Future<Repository> openTestRepo({String? path}) async {
  final db = await AppDatabase.open(
    factory: testDbFactory,
    path: path ?? inMemoryDatabasePath,
    singleInstance: false,
  );
  return Repository(db);
}

Entry out(
  double amount,
  String category, {
  String party = '',
  String date = '2026-12-10',
  String account = 'Bank',
}) => Entry(
  kind: 'out',
  amount: amount,
  category: category,
  party: party,
  date: date,
  account: account,
);

Entry inn(
  double amount,
  String category, {
  String party = '',
  String date = '2026-12-01',
  String account = 'Bank',
}) => Entry(
  kind: 'in',
  amount: amount,
  category: category,
  party: party,
  date: date,
  account: account,
);

class FakeAuth implements Authenticator {
  FakeAuth({this.supported = true, this.succeed = true});
  bool supported;
  bool succeed;
  int calls = 0;
  @override
  Future<bool> isSupported() async => supported;
  @override
  Future<bool> authenticate(String reason) async {
    calls++;
    return succeed;
  }
}

/// A Play Billing stand-in. [owned] is what a restore reports.
class FakeBilling implements BillingGateway {
  final StreamController<List<PurchaseDetails>> _c =
      StreamController<List<PurchaseDetails>>.broadcast();
  bool available = true;
  bool owned = false;
  int completed = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _c.stream;
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<ProductDetails?> product() async => ProductDetails(
    id: proProductId,
    title: 'Money Tracker Pro',
    description: 'Pro',
    price: '₹299.00',
    rawPrice: 299,
    currencyCode: 'INR',
  );
  @override
  Future<bool> buy(ProductDetails product) async {
    scheduleMicrotask(() => _c.add([purchase(PurchaseStatus.purchased)]));
    return true;
  }

  @override
  Future<void> restore() async {
    scheduleMicrotask(
      () => _c.add(owned ? [purchase(PurchaseStatus.restored)] : []),
    );
  }

  @override
  Future<void> complete(PurchaseDetails p) async => completed++;

  static PurchaseDetails purchase(PurchaseStatus s) => PurchaseDetails(
    productID: proProductId,
    verificationData: PurchaseVerificationData(
      localVerificationData: '',
      serverVerificationData: '',
      source: 'test',
    ),
    transactionDate: '0',
    status: s,
  )..pendingCompletePurchase = true;

  Future<void> close() => _c.close();
}

/// A full [AppState] on an in-memory database, without plugins.
Future<AppState> makeState({
  Repository? repo,
  bool pro = false,
  SecretStore? secrets,
  Authenticator? auth,
}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final r = repo ?? await openTestRepo();
  final p = ProService(repo: r, billing: null, debugUnlock: pro);
  await p.init();
  final s = AppState(
    repo: r,
    pro: p,
    secrets: secrets ?? MemorySecretStore(),
    lock: AppLockController(auth ?? FakeAuth()),
    notifications: false,
    dbFactory: testDbFactory,
  );
  await s.load();
  return s;
}

/// The real starting-data file, as the app bundles it.
/// A made-up file shaped like the owner's starting data (the real one is
/// kept out of git).
String seedJson() => File('test/fixtures/sample_data.json').readAsStringSync();
