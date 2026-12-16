/// The calm Pro sheet, shown only at the moment a limit is hit.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../services/pro.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';

/// Shows the Pro sheet. Returns true if Pro is active afterwards.
Future<bool> showPaywall(BuildContext context, {required String reason}) async {
  final app = context.appRead;
  final t = context.colors;
  await showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => t.wrap(
      AppScope(
        state: app,
        child: _Paywall(reason: reason),
      ),
    ),
  );
  return app.pro.isPro;
}

/// Checks a counted limit; shows the Pro sheet if it's used up.
Future<bool> checkLimit(
  BuildContext context,
  Limit limit,
  String reason,
) async {
  final app = context.appRead;
  if (await app.pro.canUse(limit)) return true;
  if (!context.mounted) return false;
  return showPaywall(context, reason: reason);
}

/// Checks a Pro-only feature.
Future<bool> checkPro(BuildContext context, String reason) async {
  final app = context.appRead;
  if (app.pro.isPro) return true;
  return showPaywall(context, reason: reason);
}

class _Paywall extends StatefulWidget {
  const _Paywall({required this.reason});
  final String reason;
  @override
  State<_Paywall> createState() => _PaywallState();
}

class _PaywallState extends State<_Paywall> {
  bool _busy = false;
  String? _note;
  // Kept so dispose() never looks up the tree.
  late final ProService _pro;

  @override
  void initState() {
    super.initState();
    _pro = context.appRead.pro;
    _pro.addListener(_onPro);
  }

  void _onPro() {
    if (!mounted) return;
    if (_pro.isPro) {
      Navigator.of(context).pop();
    } else {
      setState(() => _note = _pro.lastError);
    }
  }

  @override
  void dispose() {
    _pro.removeListener(_onPro);
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final pro = app.pro;
    final t = context.colors;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: t.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      CupertinoIcons.star_fill,
                      color: t.onAccent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Money Tracker Pro',
                      style: TextStyle(
                        color: t.text,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                widget.reason,
                style: TextStyle(color: t.secondaryText, fontSize: 15),
              ),
              const SizedBox(height: 14),
              AppCard(
                child: Column(
                  children: [
                    for (final b in proBenefits)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              CupertinoIcons.checkmark_circle_fill,
                              color: t.moneyIn,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                b,
                                style: TextStyle(color: t.text, fontSize: 15),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'One payment of ${pro.price}. Yours for life, on this Google account.',
                textAlign: TextAlign.center,
                style: AppText.sub(t),
              ),
              const SizedBox(height: 14),
              if (personalProBuild) ...[
                Text(
                  'This is your personal copy: everything in Pro is already on, for good. Nothing to buy or start.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.moneyIn, fontSize: 15),
                ),
                const SizedBox(height: 8),
              ] else ...[
                if (!pro.trialUsed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PrimaryButton(
                      'Start 7-day free trial',
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              await pro.startTrial();
                            }),
                    ),
                  ),
                PrimaryButton(
                  'Get Pro for ${pro.price}',
                  tinted: !pro.trialUsed,
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          final r = await pro.buy();
                          if (r == PurchaseOutcome.unavailable && mounted) {
                            setState(
                              () => _note = "Google Play isn't available right now. Check your connection and try again.",
                            );
                          }
                        }),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  if (!personalProBuild)
                    Expanded(
                      child: CupertinoButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                final ok = await pro.restore();
                                if (mounted) {
                                  setState(
                                    () => _note = ok
                                        ? 'Checking your purchases with Google Play…'
                                        : "Google Play isn't available right now.",
                                  );
                                }
                              }),
                        child: Text(
                          'Restore purchase',
                          style: TextStyle(color: t.accentText, fontSize: 16),
                        ),
                      ),
                    ),
                  Expanded(
                    child: CupertinoButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        personalProBuild ? 'Close' : 'Not now',
                        style: TextStyle(color: t.secondaryText, fontSize: 16),
                      ),
                    ),
                  ),
                ],
              ),
              if (_busy) const CupertinoActivityIndicator(),
              if (_note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _note!,
                    textAlign: TextAlign.center,
                    style: AppText.sub(t),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
