import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart' show ReorderableListView;

import '../data/repository.dart';
import '../icons.dart';
import '../models/models.dart';
import '../seed_personal.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/data_builder.dart';
import '../widgets/entry_form.dart';
import 'settings_screen.dart';

class LogData {
  LogData(this.inn, this.out, this.entries, this.shortcuts, this.form);
  final double inn, out;
  final List<Entry> entries;
  final List<Shortcut> shortcuts;
  final EntryFormData form;
}

Future<EntryFormData> loadFormData(Repository r) async => EntryFormData(
  accounts: await r.accounts(),
  suggestionsOut: await r.partySuggestions('out'),
  suggestionsIn: await r.partySuggestions('in'),
  useCounts: await r.partyUseCounts(),
);

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});
  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  final _formKey = GlobalKey<EntryFormState>();
  final _scroll = ScrollController();
  bool _editShortcuts = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<LogData> _load(Repository r) async {
    final m = currentMonth();
    final totals = await r.monthTotals(m);
    return LogData(
      totals.inn,
      totals.out,
      await r.entriesForMonth(m),
      await r.shortcuts(),
      await loadFormData(r),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final t = context.colors;
    return TabPage(
      title: 'Daily log',
      controller: _scroll,
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () => pushPage<void>(
          context,
          const SettingsScreen(),
        ).then((_) => app.endPreview()),
        child: Semantics(
          label: 'Settings',
          child: Icon(CupertinoIcons.gear, color: t.accentText, size: 26),
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(fmtDate(today()), style: AppText.small(t)),
        ),
        DataBuilder<LogData>(
          load: _load,
          builder: (context, d) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SummaryCard(inn: d.inn, out: d.out),
              if (_ExpectedNote.parse(app.setting(logNoteKey)) case final n?)
                _ExpectedNote(items: n),
              if (app.backupReminderDue && d.entries.isNotEmpty)
                const _BackupNudge(),
              const TipCard(
                tab: 'log',
                text: 'Fill in the form below to add money in or out. Save it as a shortcut to repeat it in one tap.',
              ),
              const SizedBox(height: 12),
              _Shortcuts(
                shortcuts: d.shortcuts,
                editing: _editShortcuts,
                onToggleEdit: () =>
                    setState(() => _editShortcuts = !_editShortcuts),
                onUse: (s) => _formKey.currentState?.prefill(s),
              ),
              const SectionHeader('New entry'),
              EntryForm(key: _formKey, data: d.form),
              const SectionHeader('This month'),
              _EntryList(
                entries: d.entries,
                form: d.form,
                onEmptyAction: () => _scroll.animateTo(
                  0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOut,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Money you expect soon, from your starting data. Shown until its date.
class _ExpectedNote extends StatelessWidget {
  const _ExpectedNote({required this.items});
  final List<Map<String, Object?>> items;

  /// The items to show today, or null once the note has expired.
  static List<Map<String, Object?>>? parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, Object?>;
      final until = j['until'] as String?;
      if (until == null || today().compareTo(until) > 0) return null;
      final items = [
        for (final e in j['items']! as List<Object?>)
          e! as Map<String, Object?>,
      ];
      return items.isEmpty ? null : items;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Expected soon', style: AppText.small(t)),
            const SizedBox(height: 6),
            for (final e in items)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '${e['what']} · by ${fmtDate('${e['by']}')}',
                        style: AppText.body(t),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      e['amount'] is num ? inr(e['amount']! as num) : '',
                      style: AppText.amount(t, color: t.moneyIn),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.inn, required this.out});
  final double inn, out;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final net = inn - out;
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Left this month', style: AppText.small(t)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: CountUp(
              net,
              style: AppText.hero(t)
                  .copyWith(color: net < 0 ? t.moneyOut : t.text),
            ),
          ),
          const SizedBox(height: 12),
          Container(height: 0.5, color: t.separator),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _Figure(label: 'Money in', value: inn, color: t.moneyIn),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Figure(
                  label: 'Money out',
                  value: out,
                  color: t.moneyOut,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.small(t)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: CountUp(
            value,
            style: AppText.amount(
              t,
              color: color,
              size: 20,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _BackupNudge extends StatelessWidget {
  const _BackupNudge();
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            Icon(CupertinoIcons.cloud_upload, color: t.accentText),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                app.lastBackup == null
                    ? 'Your data lives only on this phone. Save a backup file now and then.'
                    : 'Last backup ${fmtDate(app.lastBackup)}. Time to save a fresh one?',
                style: TextStyle(color: t.text, fontSize: 14),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: () => pushPage<void>(context, const BackupScreen()),
              child: Text(
                'Back up',
                style: TextStyle(
                  color: t.accentText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.all(6),
              minimumSize: const Size(32, 32),
              onPressed: app.hideBackupReminder,
              child: Semantics(
                label: 'Hide for this month',
                child: Icon(
                  CupertinoIcons.xmark,
                  size: 16,
                  color: t.secondaryText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts({
    required this.shortcuts,
    required this.editing,
    required this.onToggleEdit,
    required this.onUse,
  });
  final List<Shortcut> shortcuts;
  final bool editing;
  final VoidCallback onToggleEdit;
  final ValueChanged<Shortcut> onUse;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final repo = context.appRead.repo;
    if (shortcuts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Text(
          'Your shortcuts appear here. Fill in the form once, then tap “Save as shortcut”.',
          style: AppText.sub(t),
        ),
      );
    }
    Widget chip(Shortcut s) {
      final isIn = s.kind == 'in';
      final bg = editing ? t.card : (isIn ? t.accent : t.card);
      final fg = editing ? t.moneyOut : (isIn ? t.onAccent : t.accentText);
      return Padding(
        key: ValueKey('sc${s.id}'),
        padding: const EdgeInsets.only(right: 8),
        child: CupertinoButton(
          minimumSize: const Size(40, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: bg,
          borderRadius: BorderRadius.circular(99),
          onPressed: () async {
            if (editing) {
              final ok = await confirm(
                context,
                title: 'Remove “${s.label}”?',
                message: 'This only removes the shortcut, not any entries.',
                action: 'Remove',
              );
              if (ok) await repo.deleteShortcut(s.id!);
            } else {
              onUse(s);
            }
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (editing) ...[
                Icon(CupertinoIcons.minus_circle_fill, size: 16, color: fg),
                const SizedBox(width: 4),
              ],
              if (!editing && isIn)
                Text(
                  '+ ',
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              Text(
                s.label,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              if (editing) ...[
                const SizedBox(width: 4),
                Icon(
                  CupertinoIcons.line_horizontal_3,
                  size: 16,
                  color: t.secondaryText,
                ),
              ],
            ],
          ),
        ),
      );
    }

    final editChip = CupertinoButton(
      key: const ValueKey('sc-edit'),
      minimumSize: const Size(40, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: t.card,
      borderRadius: BorderRadius.circular(99),
      onPressed: onToggleEdit,
      child: Text(
        editing ? 'Done' : 'Edit',
        style: TextStyle(
          color: t.accentText,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
    );

    return SizedBox(
      height: 44,
      child: editing
          ? Row(
              children: [
                Expanded(
                  child: ReorderableListView(
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: true,
                    proxyDecorator: (
                      Widget child,
                      int _,
                      Animation<double> _,
                    ) => child,
                    onReorderItem: (int from, int to) async {
                      final ids = [for (final s in shortcuts) s.id!];
                      ids.insert(to, ids.removeAt(from));
                      await repo.reorderShortcuts(ids);
                    },
                    children: [for (final s in shortcuts) chip(s)],
                  ),
                ),
                editChip,
              ],
            )
          : ListView(
              scrollDirection: Axis.horizontal,
              children: [for (final s in shortcuts) chip(s), editChip],
            ),
    );
  }
}

class _EntryList extends StatelessWidget {
  const _EntryList({
    required this.entries,
    required this.form,
    required this.onEmptyAction,
  });
  final List<Entry> entries;
  final EntryFormData form;
  final VoidCallback onEmptyAction;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final repo = context.appRead.repo;
    if (entries.isEmpty) {
      return EmptyState(
        text: 'No entries this month yet. Add your first one above.',
        action: 'Add an entry',
        onAction: onEmptyAction,
      );
    }
    final children = <Widget>[];
    String? day;
    for (final e in entries) {
      if (e.date != day) {
        day = e.date;
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              fmtDay(e.date),
              style: AppText.small(t).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        );
      }
      final via = e.isIn
          ? '${e.party.isNotEmpty ? 'From ${e.party} ' : ''}into ${e.account}'
          : '${e.party.isNotEmpty ? 'To ${e.party} · ' : ''}${e.account}';
      children.add(
        SwipeToDelete(
          itemKey: ValueKey('entry${e.id}'),
          confirmTitle: 'Delete this entry?',
          confirmMessage: '${e.category} · ${inr2(e.amount)}',
          onDelete: () async {
            await repo.deleteEntry(e.id!);
            if (context.mounted) showToast(context, 'Entry deleted.');
          },
          child: RowTile(
            leading: IconTile(categoryStyle(e.category), semantic: e.category),
            title: e.category,
            subtitle: [via, if (e.note.isNotEmpty) e.note].join(' · '),
            trailing: Text(
              '${e.isIn ? '+' : '−'}${inr2(e.amount)}',
              style: AppText.amount(t, color: e.isIn ? t.moneyIn : t.moneyOut),
            ),
            onTap: () => _edit(context, e),
          ),
        ),
      );
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  void _edit(BuildContext context, Entry e) {
    pushPage<void>(
      context,
      Builder(
        builder: (ctx) => SubPage(
          title: 'Edit entry',
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: ctx.colors.accentText),
            ),
          ),
          children: [
            EntryForm(
              data: form,
              editing: e,
              onSaved: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
      fullscreen: true,
    );
  }
}
