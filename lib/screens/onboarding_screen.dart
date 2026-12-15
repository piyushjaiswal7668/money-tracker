import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'settings_pages.dart';
import 'settings_screen.dart';

/// Three short, skippable welcome pages. Asks for nothing.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _content = [
    (
      CupertinoIcons.arrow_up_arrow_down,
      'Track every rupee',
      'What came in, what went out, who it was from or to.',
    ),
    (
      Icons.trending_up,
      'Loans, SIPs and net worth',
      'All in one place, with the month you’ll be debt-free.',
    ),
    (
      CupertinoIcons.lock_shield,
      'Private by design',
      'No account, no ads. Your data stays on this phone.',
    ),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _finish() => context.appRead.finishOnboarding();

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final last = _page == _content.length - 1;
    return CupertinoPageScaffold(
      backgroundColor: t.background,
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: AnimatedOpacity(
                opacity: last ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: CupertinoButton(
                  onPressed: last
                      ? null
                      : () => _pages.animateToPage(
                          _content.length - 1,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOut,
                        ),
                  child: Text('Skip', style: TextStyle(color: t.accentText)),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _content.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) {
                  final (icon, title, body) = _content[i];
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 24,
                    ),
                    child: Column(
                      children: [
                        const SizedBox(height: 24),
                        Container(
                          width: 110,
                          height: 110,
                          decoration: BoxDecoration(
                            color: t.accentWash,
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Icon(icon, size: 54, color: t.accentText),
                        ),
                        const SizedBox(height: 32),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: AppText.hero(t).copyWith(fontSize: 28),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          body,
                          textAlign: TextAlign.center,
                          style: AppText.body(t)
                              .copyWith(color: t.secondaryText, fontSize: 18),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Semantics(
              label: 'Page ${_page + 1} of ${_content.length}',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _content.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.all(4),
                      width: i == _page ? 20 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? t.accent : t.separator,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: last
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PrimaryButton('Start fresh', onPressed: _finish),
                        const SizedBox(height: 10),
                        PrimaryButton(
                          'Import from Excel/CSV',
                          tinted: true,
                          onPressed: () async {
                            await _finish();
                            if (context.mounted) {
                              await pushPage<void>(context, const ImportPage());
                            }
                          },
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            CupertinoButton(
                              onPressed: () async {
                                if (await restoreFromFileFlow(context)) {
                                  await _finish();
                                }
                              },
                              child: Text(
                                'Restore a backup',
                                style: TextStyle(
                                  color: t.accentText,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            CupertinoButton(
                              onPressed: () async {
                                if (await restoreFromDriveFlow(context)) {
                                  await _finish();
                                }
                              },
                              child: Text(
                                'Restore from Google Drive',
                                style: TextStyle(
                                  color: t.accentText,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : PrimaryButton(
                      'Next',
                      onPressed: () => _pages.nextPage(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Covers the app while it's locked.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.appRead.lock.unlock();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return CupertinoPageScaffold(
      backgroundColor: t.background,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.lock_fill, size: 56, color: t.accent),
                const SizedBox(height: 16),
                Text(
                  'Money Tracker is locked',
                  style: AppText.title(t).copyWith(fontSize: 22),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                PrimaryButton(
                  'Unlock',
                  onPressed: () => context.appRead.lock.unlock(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
