import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../data/repository.dart';
import '../models/catalog.dart';
import '../models/models.dart';
import '../services/ai_reader.dart';
import '../services/holdings_parser.dart';
import '../services/pro.dart';
import '../services/secrets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/paywall.dart';
import 'settings_screen.dart' show AiSettingsPage;
import 'wealth_forms.dart';

/// Reads holdings from a screenshot (on the phone, or with the user's own AI
/// key) and lets the user check every number before saving.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  XFile? _file;
  Uint8List? _bytes;
  bool _busy = false;
  String? _status;
  List<_Row>? _rows;
  List<Investment> _existing = [];

  Future<void> _pick() async {
    final f = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2400,
      imageQuality: 90,
    );
    if (f == null) return;
    final b = await f.readAsBytes();
    setState(() {
      _file = f;
      _bytes = b;
      _rows = null;
      _status = null;
    });
  }

  Future<void> _readOffline() async {
    if (_file == null) return;
    if (!await checkLimit(
      context,
      Limit.offlineScans,
      'Free reads 3 screenshots. Pro reads as many as you like.',
    )) {
      return;
    }
    if (!mounted) return;
    final app = context.appRead;
    setState(() {
      _busy = true;
      _status = 'Reading on this phone…';
    });
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(
        InputImage.fromFilePath(_file!.path),
      );
      final rows = parseHoldingsText(text.text);
      await app.pro.recordUse(Limit.offlineScans);
      await _show(rows);
    } catch (e) {
      if (mounted) {
        await showMessage(
          context,
          "Couldn't read the screenshot",
          'Try a clearer screenshot, or add the numbers yourself.',
        );
      }
    } finally {
      await recognizer.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _readAi() async {
    if (_bytes == null) return;
    final app = context.appRead;
    if (!app.pro.isPro) {
      await showPaywall(
        context,
        reason:
            'Reading screenshots with AI, using your own key, comes with Pro.',
      );
      return;
    }
    if (!app.aiEnabled ||
        (await app.secrets.read(SecretKeys.aiKey))?.isNotEmpty != true) {
      if (!mounted) return;
      final go = await confirm(
        context,
        title: 'Set up AI reading first',
        message: 'Add your own Anthropic or OpenAI key and turn AI reading on. The screenshot is sent only to the provider you choose.',
        action: 'Set up',
        destructive: false,
      );
      if (go && mounted) await pushPage<void>(context, const AiSettingsPage());
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Sending to ${aiProviderNames[app.aiProvider]}…';
    });
    try {
      final rows = await app.ai.readHoldings(_bytes!, app.aiConfig);
      await _show(rows);
    } on AiError catch (e) {
      if (mounted) await showMessage(context, "AI couldn't read it", e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _show(List<Holding> found) async {
    final repo = context.appRead.repo;
    _existing = await repo.investments();
    final rows = <_Row>[];
    for (final h in found) {
      h.complete();
      if (!h.usable) continue;
      rows.add(_Row(h, _match(h.name, _existing)));
    }
    if (!mounted) return;
    if (rows.isEmpty) {
      setState(() => _status = null);
      final manual = await confirm(
        context,
        title: 'No holdings found',
        message: 'Nothing readable was found in this screenshot. You can add the numbers yourself instead.',
        action: 'Add manually',
        destructive: false,
      );
      if (manual && mounted) {
        await pushPage<void>(context, const InvestmentForm(), fullscreen: true);
      }
      return;
    }
    setState(() {
      _rows = rows;
      _status = null;
    });
  }

  static int? _match(String name, List<Investment> list) {
    final words = _words(name);
    if (words.isEmpty) return null;
    int? best;
    var bestScore = 0.0;
    for (final i in list) {
      final w = _words(i.name);
      if (w.isEmpty) continue;
      final common = words.intersection(w).length;
      final score =
          common / (words.length < w.length ? words.length : w.length);
      if (score > bestScore) {
        bestScore = score;
        best = i.id;
      }
    }
    return bestScore >= 0.6 ? best : null;
  }

  static Set<String> _words(String s) => s
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where(
        (w) =>
            w.length > 1 &&
            !const {
              'fund',
              'plan',
              'growth',
              'direct',
              'regular',
              'option',
              'the',
              'of',
            }.contains(w),
      )
      .toSet();

  Future<void> _save() async {
    final app = context.appRead;
    final rows = _rows!.where((r) => r.include).toList();
    if (rows.isEmpty) return;
    final newOnes = rows.where((r) => r.matchId == null).length;
    if (!app.pro.isPro &&
        newOnes > 0 &&
        await app.repo.investmentCount() + newOnes >
            freeAllowance[Limit.investments]!) {
      if (mounted) {
        await showPaywall(
          context,
          reason: 'Free covers 3 investments. Pro tracks as many as you have. You can still update the ones you already have.',
        );
      }
      return;
    }
    final n = await app.repo.applyHoldings([
      for (final r in rows)
        HoldingUpdate(
          name: r.h.name.trim(),
          type: r.h.type,
          units: r.h.units,
          avgPrice: r.h.avgPrice,
          currentPrice: r.h.currentPrice,
          invested: r.h.invested,
          currentValue: r.h.currentValue,
          matchId: r.matchId,
        ),
    ]);
    if (!mounted) return;
    showToast(context, n == 1 ? 'Saved 1 holding.' : 'Saved $n holdings.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final app = context.app;
    return SubPage(
      title: 'Read a screenshot',
      children: [
        const SizedBox(height: 8),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_bytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Image.memory(
                      _bytes!,
                      fit: BoxFit.contain,
                      semanticLabel: 'Chosen screenshot',
                    ),
                  ),
                )
              else
                Text(
                  'Works with ULIP statements, Zerodha / Groww / Upstox holdings and mutual fund apps.',
                  style: AppText.sub(t),
                ),
              const SizedBox(height: 12),
              PrimaryButton(
                _bytes == null ? 'Choose a screenshot' : 'Choose another',
                tinted: true,
                icon: CupertinoIcons.photo,
                onPressed: _busy ? null : _pick,
              ),
              if (_bytes != null) ...[
                const SizedBox(height: 10),
                PrimaryButton(
                  'Read on this phone',
                  icon: CupertinoIcons.doc_text_viewfinder,
                  onPressed: _busy ? null : _readOffline,
                ),
                const SizedBox(height: 4),
                Text(
                  app.pro.isPro
                      ? 'Free and private: nothing leaves your phone.'
                      : 'Free and private: nothing leaves your phone. 3 free reads, then Pro.',
                  style: AppText.small(t),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  'Read with AI',
                  tinted: true,
                  icon: CupertinoIcons.sparkles,
                  onPressed: _busy ? null : _readAi,
                ),
                const SizedBox(height: 4),
                Text(
                  'Better with messy screenshots. Pro, with your own key; the image goes only to the provider you chose.',
                  style: AppText.small(t),
                ),
              ],
            ],
          ),
        ),
        if (_busy)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const CupertinoActivityIndicator(),
                const SizedBox(height: 8),
                Text(_status ?? '', style: AppText.sub(t)),
              ],
            ),
          ),
        if (_rows != null && !_busy) ...[
          SectionHeader('Check before saving (${_rows!.length})'),
          for (final r in _rows!)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _RowEditor(
                row: r,
                existing: _existing,
                onChanged: () => setState(() {}),
              ),
            ),
          PrimaryButton(
            'Save ${_rows!.where((r) => r.include).length} holdings',
            onPressed: _rows!.any((r) => r.include) ? _save : null,
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

class _Row {
  _Row(this.h, this.matchId);
  final Holding h;
  int? matchId;
  bool include = true;
}

class _RowEditor extends StatefulWidget {
  const _RowEditor({
    required this.row,
    required this.existing,
    required this.onChanged,
  });
  final _Row row;
  final List<Investment> existing;
  final VoidCallback onChanged;
  @override
  State<_RowEditor> createState() => _RowEditorState();
}

class _RowEditorState extends State<_RowEditor> {
  late final Holding h = widget.row.h;
  late final _name = TextEditingController(text: h.name);
  late final _units = TextEditingController(text: _num(h.units));
  late final _avg = TextEditingController(text: _num(h.avgPrice));
  late final _price = TextEditingController(text: _num(h.currentPrice));
  late final _invested = TextEditingController(text: plainAmount(h.invested));
  late final _value = TextEditingController(text: plainAmount(h.currentValue));

  static String _num(double? v) =>
      v == null ? '' : v.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');

  @override
  void dispose() {
    for (final c in [_name, _units, _avg, _price, _invested, _value]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final r = widget.row;
    final match = widget.existing.where((i) => i.id == r.matchId).firstOrNull;
    final choices = [
      'New investment',
      for (final i in widget.existing) 'Updates ${i.name}',
    ];
    Widget num(
      String label,
      TextEditingController c,
      void Function(double?) set,
    ) => FieldRow(
      label: label,
      child: InlineField(
        controller: c,
        placeholder: '–',
        keyboardType: amountKeyboard,
        inputFormatters: amountFormatters,
        maxLength: 16,
        semanticLabel: label,
        onChanged: (s) => set(s.trim().isEmpty ? null : parseAmount(s)),
      ),
    );
    return Opacity(
      opacity: r.include ? 1 : 0.55,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Group(
            children: [
              FieldRow(
                label: 'Include',
                child: CupertinoSwitch(
                  value: r.include,
                  activeTrackColor: t.accent,
                  onChanged: (v) {
                    setState(() => r.include = v);
                    widget.onChanged();
                  },
                ),
              ),
              FieldRow(
                label: 'Name',
                child: InlineField(
                  controller: _name,
                  semanticLabel: 'Holding name',
                  maxLength: 80,
                  onChanged: (s) => h.name = s,
                ),
              ),
              FieldRow(
                label: 'Saves to',
                child: PickerValue(
                  text: match == null
                      ? 'New investment'
                      : 'Updates ${match.name}',
                  onTap: () async {
                    final cur = match == null
                        ? 0
                        : widget.existing.indexOf(match) + 1;
                    final i = await pickFromList(
                      context,
                      choices,
                      cur,
                      title: 'Save this holding to',
                    );
                    if (i == null) return;
                    setState(
                      () =>
                          r.matchId = i == 0 ? null : widget.existing[i - 1].id,
                    );
                  },
                ),
              ),
              if (match == null)
                FieldRow(
                  label: 'Type',
                  child: PickerValue(
                    text: h.type,
                    onTap: () async {
                      final i = await pickFromList(
                        context,
                        investmentTypes,
                        investmentTypes
                            .indexOf(h.type)
                            .clamp(0, investmentTypes.length - 1),
                        title: 'Type',
                      );
                      if (i != null) {
                        setState(() => h.type = investmentTypes[i]);
                      }
                    },
                  ),
                ),
              num('Units', _units, (v) => h.units = v),
              num('Avg price', _avg, (v) => h.avgPrice = v),
              num('Price now', _price, (v) => h.currentPrice = v),
              num('Invested', _invested, (v) => h.invested = v),
              num('Worth now', _value, (v) => h.currentValue = v),
            ],
          ),
          if (h.invested != null && h.currentValue != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                'Gain ${signedInr(h.currentValue! - h.invested!)}',
                style: AppText.sub(t),
              ),
            ),
        ],
      ),
    );
  }
}
