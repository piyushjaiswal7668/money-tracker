import 'dart:convert';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart' show Icons;

import '../models/models.dart';
import '../privacy_policy.dart';
import '../services/import_template.dart';
import '../services/importer.dart';
import '../services/platform.dart';
import '../services/pro.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';
import '../widgets/paywall.dart';
import 'account_screen.dart';
import 'settings_screen.dart' show shareBytes;

/// Where "Send feedback" opens an email. Set your own address here before
/// publishing; when empty, the mail app opens with only the subject filled.
const String feedbackEmail = '';

const Map<Appearance, String> appearanceNames = {
  Appearance.system: 'System',
  Appearance.light: 'Light',
  Appearance.dark: 'Dark',
};

const Map<AppIconId, Color> appIconColors = {
  AppIconId.blue: Color(0xFF007AFF),
  AppIconId.black: Color(0xFF000000),
  AppIconId.sand: Color(0xFFA2845E),
  AppIconId.gold: Color(0xFFD4A017),
};

// ─────────────────────────── Appearance ───────────────────────────

class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    final platform = MediaQuery.platformBrightnessOf(context);
    final b = switch (app.appearance) {
      Appearance.light => Brightness.light,
      Appearance.dark => Brightness.dark,
      Appearance.system => platform,
    };
    return SubPage(
      title: 'Appearance',
      children: [
        if (app.previewing)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Preview', style: AppText.title(t)),
                  const SizedBox(height: 4),
                  Text(
                    'You’re trying a Pro look. It goes back to Classic when you leave Settings.',
                    style: AppText.sub(t),
                  ),
                  const SizedBox(height: 10),
                  PrimaryButton(
                    'Unlock with Pro',
                    onPressed: () => showPaywall(
                      context,
                      reason: 'Keep this look, plus everything else in Pro.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SectionHeader('Mode'),
        CupertinoSlidingSegmentedControl<Appearance>(
          groupValue: app.appearance,
          thumbColor: t.card,
          backgroundColor: t.fill,
          children: {
            for (final a in Appearance.values)
              a: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  appearanceNames[a]!,
                  style: TextStyle(color: t.text),
                ),
              ),
          },
          onValueChanged: (a) {
            if (a != null) app.setAppearance(a);
          },
        ),
        const SectionHeader('Theme'),
        LayoutBuilder(
          builder: (context, c) {
            final w = (c.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final id in ThemeId.values)
                  _Swatch(
                    width: w,
                    theme: AppTheme.build(
                      id,
                      id == app.shownTheme ? app.shownAccent : AccentId.theme,
                      b,
                    ),
                    label: themeNames[id]!,
                    pro: id != ThemeId.classic,
                    selected: id == app.shownTheme,
                    onTap: () =>
                        app.chooseTheme(theme: id, accent: AccentId.theme),
                  ),
              ],
            );
          },
        ),
        const SectionHeader('Accent colour'),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final a in AccentId.values)
              _Dot(
                color: a == AccentId.theme
                    ? AppTheme.build(app.shownTheme, AccentId.theme, b).accent
                    : (b == Brightness.dark
                          ? accentColors[a]!.$2
                          : accentColors[a]!.$1),
                label: accentNames[a]!,
                selected: a == app.shownAccent,
                onTap: () => app.chooseTheme(accent: a),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(accentNames[app.shownAccent]!, style: AppText.sub(t)),
        const SectionHeader('App icon (Pro)'),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          children: [
            for (final i in AppIconId.values)
              Semantics(
                button: true,
                selected: i == app.appIcon,
                label: '${appIconNames[i]} app icon',
                child: GestureDetector(
                  onTap: () async {
                    if (!await app.chooseIcon(i)) {
                      if (context.mounted) {
                        await showPaywall(
                          context,
                          reason: 'Pick a different app icon with Pro.',
                        );
                      }
                    } else if (context.mounted) {
                      showToast(
                        context,
                        'Icon changed. Your home screen may take a moment to update.',
                      );
                    }
                  },
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: appIconColors[i],
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: i == app.appIcon ? t.accent : t.separator,
                            width: i == app.appIcon ? 3 : 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          '₹',
                          style: TextStyle(
                            color: Color(0xFFFFFFFF),
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(appIconNames[i]!, style: AppText.small(t)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Money in is always green and money out always red, in every theme.',
          style: AppText.small(t),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.width,
    required this.theme,
    required this.label,
    required this.pro,
    required this.selected,
    required this.onTap,
  });
  final double width;
  final AppTheme theme;
  final String label;
  final bool pro;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final p = theme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label theme${pro ? ', Pro' : ''}',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: width,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? t.accent : t.separator,
              width: selected ? 3 : 1,
            ),
          ),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Mini summary card.
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(8),
                    border: p.cardBorder == null
                        ? null
                        : Border.all(color: p.cardBorder!),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'This month',
                        style: TextStyle(color: p.secondaryText, fontSize: 10),
                      ),
                      FittedBox(
                        child: Text(
                          '₹42,500',
                          style: TextStyle(
                            color: p.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            Text(
                              '+₹60k',
                              style: TextStyle(
                                color: p.moneyIn,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '−₹17k',
                              style: TextStyle(
                                color: p.moneyOut,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 14,
                        decoration: BoxDecoration(
                          color: p.accent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (pro)
                      Text(
                        'PRO',
                        style: TextStyle(
                          color: p.accentText,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected ? t.text : t.separator,
              width: selected ? 3 : 1,
            ),
          ),
          child: selected
              ? const Icon(
                  CupertinoIcons.checkmark,
                  color: Color(0xFFFFFFFF),
                  size: 20,
                )
              : null,
        ),
      ),
    );
  }
}

// ─────────────────────────── Import ───────────────────────────

class ImportPage extends StatefulWidget {
  const ImportPage({super.key});
  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  ImportPreview? _preview;
  String? _fileName;

  Future<void> _pick() async {
    if (!await checkLimit(
      context,
      Limit.imports,
      'Free imports 1 file. Pro imports as many as you like.',
    )) {
      return;
    }
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: importExtensions,
      dialogTitle: 'Choose a spreadsheet',
    );
    if (f == null || !mounted) return;
    try {
      final bytes = await f.readAsBytes();
      final p = parseImportFile(f.name, bytes);
      setState(() {
        _preview = p;
        _fileName = f.name;
      });
    } on ImportException catch (e) {
      if (mounted) {
        await showMessage(context, "Couldn't import this file", e.message);
      }
    } catch (e) {
      if (mounted) {
        await showMessage(
          context,
          "Couldn't import this file",
          'Save it as .xlsx or .csv and try again.',
        );
      }
    }
  }

  Future<void> _import() async {
    final app = context.appRead;
    final p = _preview!;
    try {
      await app.repo.importEntries(_fileName!, p.rows);
      await app.pro.recordUse(Limit.imports);
      app.afterBigChange();
      if (!mounted) return;
      showToast(context, 'Imported ${p.rows.length} entries.');
      setState(() => _preview = null);
    } on ValidationException catch (e) {
      if (mounted) await showMessage(context, "Couldn't import", e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final p = _preview;
    return SubPage(
      title: 'Import',
      children: [
        const SizedBox(height: 8),
        Text(
          'Pick a .csv, .xlsx, .xls or .xlsm file with a Date column and an Amount column (or Debit and Credit, like a bank statement). '
          'Type, Category, From/To, Paid from and Note are used when present. Rows dated after today are left out.',
          style: AppText.sub(t),
        ),
        const SizedBox(height: 12),
        PrimaryButton(
          'Choose a file',
          icon: CupertinoIcons.doc,
          tinted: p != null,
          onPressed: _pick,
        ),
        if (p == null) ...[
          const SectionHeader('Not in this format yet?'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Fill in the template, or let an AI chat of your choice convert your records: copy the prompt, paste it there with your data, save the reply as a .csv file and import it here. This app sends nothing anywhere.',
                  style: AppText.sub(t),
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  'Share the template (CSV)',
                  tinted: true,
                  icon: CupertinoIcons.table,
                  onPressed: () => shareBytes(
                    context,
                    Uint8List.fromList(utf8.encode(importTemplateCsv())),
                    importTemplateName,
                    'text/csv',
                  ),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  'Copy the AI prompt',
                  tinted: true,
                  icon: CupertinoIcons.doc_on_clipboard,
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: importAiPrompt()),
                    );
                    if (context.mounted) {
                      showToast(
                        context,
                        'Prompt copied. Paste it into your AI chat with your data.',
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ],
        if (p != null) ...[
          const SectionHeader('Preview'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fileName ?? '',
                  style: AppText.title(t),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Text(
                  '${p.rows.length} entries · ${fmtDate(p.firstDate)} – ${fmtDate(p.lastDate)}',
                  style: AppText.body(t),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 14,
                  children: [
                    Text(
                      'In ${inr(p.totalIn)}',
                      style: AppText.amount(t, color: t.moneyIn, size: 15),
                    ),
                    Text(
                      'Out ${inr(p.totalOut)}',
                      style: AppText.amount(t, color: t.moneyOut, size: 15),
                    ),
                  ],
                ),
                if (p.skipped > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${p.skipped} ${p.skipped == 1 ? 'row' : 'rows'} skipped (no date or amount).',
                      style: AppText.sub(t),
                    ),
                  ),
                if (p.future > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${p.future} ${p.future == 1 ? 'row' : 'rows'} dated after today left out. Only money that has already come in or gone out is imported.',
                      style: AppText.sub(t),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PrimaryButton('Import ${p.rows.length} entries', onPressed: _import),
        ],
        const SectionHeader('Imported files'),
        DataBuilder<List<ImportRecord>>(
          load: (r) => r.imports(),
          builder: (context, list) => list.isEmpty
              ? Text('Nothing imported yet.', style: AppText.sub(t))
              : Group(
                  children: [
                    for (final i in list)
                      RowTile(
                        title: i.name,
                        subtitle:
                            '${i.count} entries${i.firstDate != null ? ' · ${fmtDate(i.firstDate)} – ${fmtDate(i.lastDate)}' : ''}',
                        chevron: false,
                        trailing: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(44, 44),
                          child: Icon(
                            CupertinoIcons.trash,
                            color: t.moneyOut,
                            semanticLabel: 'Remove ${i.name}',
                          ),
                          onPressed: () async {
                            final repo = context.appRead.repo;
                            if (await confirm(
                              context,
                              title: 'Remove this import?',
                              message:
                                  'Deletes the ${i.count} entries that came from ${i.name}.',
                              action: 'Remove',
                            )) {
                              await repo.deleteImport(i.id);
                            }
                          },
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ─────────────────────────── Accounts ───────────────────────────

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return SubPage(
      title: 'Accounts',
      children: [
        const SizedBox(height: 8),
        Text(
          'These show up in “Paid from” and “Received in”. Add your own banks, cards and wallets, or pots like “Family account” and “Salary account”: money received into one and paid from it shows as its balance. Tap one to see it.',
          style: AppText.sub(t),
        ),
        DataBuilder<(List<String>, List<String>)>(
          load: (r) async => (await r.accounts(), await r.customAccounts()),
          builder: (context, d) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Your accounts'),
              Group(
                children: [
                  for (final a in d.$1)
                    RowTile(
                      title: a,
                      subtitle: 'Balance and statement',
                      onTap: () =>
                          pushPage<void>(context, AccountScreen(account: a)),
                      chevron: !d.$2.contains(a),
                      trailing: d.$2.contains(a)
                          ? CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 44),
                              child: Icon(
                                CupertinoIcons.minus_circle_fill,
                                color: t.moneyOut,
                                semanticLabel: 'Remove $a',
                              ),
                              onPressed: () async {
                                final repo = context.appRead.repo;
                                if (await confirm(
                                  context,
                                  title: 'Remove $a?',
                                  message: 'Past entries keep it.',
                                  action: 'Remove',
                                )) {
                                  await repo.removeAccount(a);
                                }
                              },
                            )
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PrimaryButton(
          'Add an account',
          tinted: true,
          icon: CupertinoIcons.add,
          onPressed: () async {
            final repo = context.appRead.repo;
            final name = await _ask(context);
            if (name == null) return;
            try {
              await repo.addAccount(name);
            } on ValidationException catch (e) {
              if (context.mounted) {
                await showMessage(context, "Couldn't add it", e.message);
              }
            }
          },
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  static Future<String?> _ask(BuildContext context) async {
    final t = context.colors;
    final c = TextEditingController();
    final r = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => t.wrap(
        CupertinoTheme(
          data: t.cupertino(),
          child: CupertinoAlertDialog(
            title: const Text('New account'),
            content: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: CupertinoTextField(
                controller: c,
                autofocus: true,
                placeholder: 'e.g. Kotak bank',
                style: TextStyle(color: t.text),
              ),
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.of(ctx).pop(c.text),
                child: const Text('Add'),
              ),
            ],
          ),
        ),
      ),
    );
    c.dispose();
    return r;
  }
}

// ─────────────────────────── Help ───────────────────────────

class HelpCard {
  const HelpCard(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

const List<HelpCard> helpCards = [
  HelpCard(
    CupertinoIcons.add_circled,
    'Adding an entry',
    'On the Log tab, choose Money out or Money in, type the amount, pick a category, and who you paid or who paid you. Tap a popular place like Swiggy or Blinkit to fill it in. Tap Add entry. Tap an entry later to change it, or swipe left to delete it.',
  ),
  HelpCard(
    CupertinoIcons.bolt,
    'Making shortcuts',
    'Fill in an entry you make often, then tap “Save as shortcut”. Next time, tap the shortcut chip at the top of the Log tab to fill everything in, check the amount, and add. Tap Edit to remove shortcuts or drag them into order.',
  ),
  HelpCard(
    CupertinoIcons.doc_text,
    'Bills and the credit-card rule',
    'Add monthly bills on the Bills tab and tick the circle when you pay. Bills paid from Bank, Cash or UPI add a money-out entry by themselves. Bills on a credit card don’t, because they’re counted when you pay the card bill, so nothing is counted twice.',
  ),
  HelpCard(
    Icons.account_balance_outlined,
    'Tracking loans and EMIs',
    'On Loans & SIPs, add each loan with its EMI and how many EMIs are paid. Tap “Paid this month’s EMI” each month: it counts the EMI and adds it to your log. You’ll see EMIs left, what’s left to pay and the month you’ll be debt-free.',
  ),
  HelpCard(
    CupertinoIcons.chart_bar_alt_fill,
    'Adding investments and updating values',
    'Add SIPs, ULIPs, FDs or stocks with what you’ve put in. “Add money” adds to both invested and worth now and logs it. “Update value” saves today’s value, so you can see your gain.',
  ),
  HelpCard(
    CupertinoIcons.photo,
    'Reading a screenshot, offline or with AI',
    'Take a screenshot of your ULIP statement or broker holdings. In Loans & SIPs, tap “Choose a screenshot”, then “Read on this phone”. Nothing leaves your phone. With Pro and your own key, “Read with AI” handles messy screenshots. You always check every number before saving.',
  ),
  HelpCard(
    CupertinoIcons.arrow_down_doc,
    'Importing a spreadsheet',
    'Settings → Import. Pick a .csv or Excel file with Date and Amount columns (or Debit and Credit from a bank statement). You’ll see a preview first. Each imported file can be removed in one go. Not in that layout? Share the template, or copy the AI prompt and paste it into any AI chat with your records.',
  ),
  HelpCard(
    CupertinoIcons.cloud_upload,
    'Backing up and restoring',
    'Settings → Backup & restore → Save to phone (pick Downloads), or Share backup file to send it to Drive, email or another phone. Add a password to protect it, but don’t forget it. To restore, choose Restore from file. With Pro, backups can go to your own Google Drive automatically.',
  ),
  HelpCard(
    CupertinoIcons.device_phone_portrait,
    'Moving to a new phone',
    'On the old phone, save a backup file and send it to the new phone with Quick Share, WhatsApp or email. Install Money Tracker on the new phone and tap “Restore a backup” on the welcome screen. If you used Drive backup, tap “Restore from Google Drive” instead. Set your AI key and app lock again afterwards.',
  ),
];

class HelpPage extends StatefulWidget {
  const HelpPage({super.key});
  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final q = _q.trim().toLowerCase();
    final cards = helpCards
        .where(
          (c) =>
              q.isEmpty ||
              c.title.toLowerCase().contains(q) ||
              c.body.toLowerCase().contains(q),
        )
        .toList();
    return SubPage(
      title: 'How to use',
      children: [
        const SizedBox(height: 8),
        CupertinoSearchTextField(
          placeholder: 'Search help',
          style: TextStyle(color: t.text),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: 12),
        if (cards.isEmpty)
          Text('Nothing matches “$_q”.', style: AppText.sub(t)),
        for (final c in cards)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: t.accentWash,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(c.icon, color: t.accentText),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.title, style: AppText.title(t)),
                        const SizedBox(height: 4),
                        Text(
                          c.body,
                          style: AppText.body(t)
                              .copyWith(fontSize: 15, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ─────────────────────────── About ───────────────────────────

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return SubPage(
      title: 'About',
      children: [
        const SizedBox(height: 16),
        Center(
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: const Color(0xFF007AFF),
              borderRadius: BorderRadius.circular(18),
            ),
            alignment: Alignment.center,
            child: const Text(
              '₹',
              style: TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 40,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(child: Text('Money Tracker', style: AppText.title(t))),
        Center(child: Text('Version $appVersion', style: AppText.sub(t))),
        const SizedBox(height: 18),
        AppCard(
          child: Text(
            'Your data never leaves this phone unless you export it or use AI reading.\n\n'
            'No account, no ads, no tracking. Drive backup, if you turn it on, goes to your own Google Drive, encrypted with your password.',
            style: AppText.body(t),
          ),
        ),
        const SizedBox(height: 12),
        Group(
          children: [
            RowTile(
              leading: Icon(CupertinoIcons.lock_shield, color: t.accent),
              title: 'Privacy policy',
              onTap: () => pushPage<void>(context, const PrivacyPolicyPage()),
            ),
            if (feedbackEmail.isNotEmpty)
              RowTile(
                leading: Icon(CupertinoIcons.mail, color: t.accent),
                title: 'Send feedback',
                onTap: () async {
                  final ok = await PlatformBridge.openUrl(
                    'mailto:$feedbackEmail?subject=${Uri.encodeComponent('Money Tracker $appVersion feedback')}',
                  );
                  if (!ok && context.mounted) {
                    await showMessage(
                      context,
                      'No email app',
                      'Install or set up an email app to send feedback.',
                    );
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ─────────────────────────── Privacy policy ───────────────────────────

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return SubPage(
      title: 'Privacy policy',
      children: [
        const SizedBox(height: 8),
        Text('Last updated $privacyPolicyUpdated', style: AppText.sub(t)),
        for (final (title, body) in privacyPolicy) ...[
          SectionHeader(title),
          AppCard(child: Text(body, style: AppText.body(t))),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}
