/// Free vs Pro. One non-consumable product, `pro_lifetime`, bought through
/// Google Play Billing (no server, no login). Ownership is checked on every
/// launch and restored automatically after a reinstall.
///
/// Debug builds are always Pro (kDebugMode). Release builds rely only on
/// Google Play; there are no codes, emails or device IDs.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../data/repository.dart';
import '../utils/money.dart';

const String proProductId = 'pro_lifetime';
const String proLaunchPrice = '₹299';
const Duration proTrialLength = Duration(days: 7);
const Duration timedFreeLength = Duration(days: 7);

/// Things with a free allowance.
enum Limit { loans, investments, offlineScans, imports, pdfReports }

const Map<Limit, int> freeAllowance = {
  Limit.loans: 2,
  Limit.investments: 3,
  Limit.offlineScans: 3,
  Limit.imports: 1,
  Limit.pdfReports: 2,
};

/// Features free for 7 days from first use.
enum TimedFeature { reminders, appLock }

/// Pro-only features.
enum ProFeature { driveBackup, aiReading, netWorthChart, themes }

const List<String> proBenefits = [
  'Unlimited loans and investments',
  'Unlimited screenshot reading, imports and PDF reports',
  'Bill reminders and app lock, always',
  'Automatic encrypted Google Drive backup',
  'Read screenshots with AI (your own key)',
  '24-month net worth chart and history',
  'Pro themes, accent colours and app icons',
];

/// The slice of Play Billing we use. Mocked in tests.
abstract class BillingGateway {
  Stream<List<PurchaseDetails>> get purchaseStream;
  Future<bool> isAvailable();
  Future<ProductDetails?> product();
  Future<bool> buy(ProductDetails product);
  Future<void> restore();
  Future<void> complete(PurchaseDetails p);
}

class PlayBillingGateway implements BillingGateway {
  final InAppPurchase _iap = InAppPurchase.instance;
  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream;
  @override
  Future<bool> isAvailable() => _iap.isAvailable();
  @override
  Future<ProductDetails?> product() async {
    final r = await _iap.queryProductDetails({proProductId});
    return r.productDetails.isEmpty ? null : r.productDetails.first;
  }

  @override
  Future<bool> buy(ProductDetails product) => _iap.buyNonConsumable(
    purchaseParam: PurchaseParam(productDetails: product),
  );
  @override
  Future<void> restore() => _iap.restorePurchases();
  @override
  Future<void> complete(PurchaseDetails p) => _iap.completePurchase(p);
}

enum PurchaseOutcome { started, unavailable, failed }

/// True only in the owner's personal copy, built with
/// `--dart-define=PERSONAL_PRO=true`. A normal build (and every Play Store
/// build) leaves it false, so Pro there comes only from Google Play.
/// No codes, emails or device IDs are involved.
const bool personalProBuild = bool.fromEnvironment('PERSONAL_PRO');

class ProService extends ChangeNotifier {
  ProService({required this.repo, required this.billing, bool? debugUnlock})
    : debugUnlock = debugUnlock ?? (kDebugMode || personalProBuild);

  final Repository repo;
  final BillingGateway? billing;

  /// True only in debug builds and the personal build (or when a test sets it).
  final bool debugUnlock;

  bool _owned = false;
  DateTime? _trialStart;
  ProductDetails? _product;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _restoring = false;
  String? lastError;

  bool get owned => _owned;
  bool get trialActive =>
      _trialStart != null && clock().isBefore(_trialStart!.add(proTrialLength));
  bool get trialUsed => _trialStart != null;
  int get trialDaysLeft {
    if (!trialActive) return 0;
    final left = _trialStart!.add(proTrialLength).difference(clock());
    return (left.inHours / 24).ceil();
  }

  bool get isPro => debugUnlock || _owned || trialActive;
  String get price => _product?.price ?? proLaunchPrice;

  /// Loads the cached state, then asks Play what this account owns.
  Future<void> init() async {
    _owned = await repo.getSetting('pro_owned') == '1';
    _trialStart = DateTime.tryParse(
      await repo.getSetting('pro_trial_start') ?? '',
    );
    notifyListeners();
    final b = billing;
    if (b == null) return;
    _sub = b.purchaseStream.listen(_onPurchases, onError: (Object _) {});
    try {
      if (!await b.isAvailable()) return;
      _product = await b.product();
      _restoring = true;
      await b.restore();
    } catch (_) {
      _restoring = false;
      // Offline or no Play Store: keep the cached state.
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    var sawPro = false;
    for (final p in list) {
      if (p.productID != proProductId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          sawPro = true;
          await _setOwned(true);
        case PurchaseStatus.error:
          lastError = p.error?.message ?? 'The purchase failed.';
        case PurchaseStatus.canceled:
        case PurchaseStatus.pending:
          break;
      }
      if (p.pendingCompletePurchase) await billing?.complete(p);
    }
    // A launch-time restore that came back without Pro means it was
    // refunded or revoked: fall back to free.
    if (_restoring && !sawPro && _owned) await _setOwned(false);
    _restoring = false;
    if (!sawPro) notifyListeners();
  }

  /// Called when Play reports this account no longer owns Pro (a refund).
  Future<void> revoke() => _setOwned(false);

  Future<void> _setOwned(bool v) async {
    if (_owned == v) return;
    _owned = v;
    await repo.setSetting('pro_owned', v ? '1' : null, notify: false);
    notifyListeners();
  }

  Future<PurchaseOutcome> buy() async {
    final b = billing;
    lastError = null;
    if (b == null || !await b.isAvailable()) return PurchaseOutcome.unavailable;
    _product ??= await b.product();
    final p = _product;
    if (p == null) return PurchaseOutcome.unavailable;
    return await b.buy(p) ? PurchaseOutcome.started : PurchaseOutcome.failed;
  }

  Future<bool> restore() async {
    final b = billing;
    if (b == null || !await b.isAvailable()) return false;
    _restoring = true;
    await b.restore();
    return true;
  }

  /// Starts the one-time 7-day trial on this phone.
  Future<bool> startTrial() async {
    if (trialUsed) return false;
    _trialStart = clock();
    await repo.setSetting(
      'pro_trial_start',
      _trialStart!.toIso8601String(),
      notify: false,
    );
    notifyListeners();
    return true;
  }

  // ─────────────────────────── limits ───────────────────────────

  Future<int> used(Limit l) async => switch (l) {
    Limit.loans => await repo.loanCount(),
    Limit.investments => await repo.investmentCount(),
    Limit.offlineScans => await repo.getCount('ocr'),
    Limit.imports => await repo.getCount('import'),
    Limit.pdfReports => await repo.getCount('pdf'),
  };

  /// Whether one more use of [l] is allowed right now.
  Future<bool> canUse(Limit l) async =>
      isPro || await used(l) < freeAllowance[l]!;

  /// Records a use of a counted feature (scans, imports, reports).
  Future<void> recordUse(Limit l) async {
    final name = switch (l) {
      Limit.offlineScans => 'ocr',
      Limit.imports => 'import',
      Limit.pdfReports => 'pdf',
      _ => null,
    };
    if (name != null) await repo.incrementCount(name);
  }

  /// Reminders and the app lock are free for 7 days from first use.
  Future<bool> canUseTimed(TimedFeature f) async {
    if (isPro) return true;
    final start = DateTime.tryParse(
      await repo.getSetting('timed_${f.name}_start') ?? '',
    );
    return start == null || clock().isBefore(start.add(timedFreeLength));
  }

  Future<void> markTimedStart(TimedFeature f) async {
    final key = 'timed_${f.name}_start';
    if (await repo.getSetting(key) == null) {
      await repo.setSetting(key, clock().toIso8601String(), notify: false);
    }
  }

  bool has(ProFeature f) => isPro;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
