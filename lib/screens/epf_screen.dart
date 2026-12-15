import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../data/logic.dart';
import '../models/models.dart';
import '../services/epf_passbook.dart';
import '../services/platform.dart';
import '../services/pro.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';
import '../widgets/common.dart';
import '../widgets/paywall.dart';
import 'wealth_forms.dart' show MonthField;
import 'wealth_screen.dart' show KvGrid;

const epfType = 'PPF / EPF / NPS';

/// Reads an EPFO member passbook (the PDF from the EPFO website, or
/// screenshots of it) on this phone and updates the EPF investment.
/// Nothing leaves the phone.
class EpfScreen extends StatefulWidget {
  const EpfScreen({super.key});
  @override
  State<EpfScreen> createState() => _EpfScreenState();
}

class _EpfScreenState extends State<EpfScreen> {
  bool _busy = false;
  String? _status;
  EpfSummary? _sum;
  List<Investment> _existing = [];
  int? _into;
  final _name = TextEditingController(text: 'EPF');
  final _growth = TextEditingController(text: '8.25');
  String? _maturity;

  @override
  void dispose() {
    _name.dispose();
    _growth.dispose();
    super.dispose();
  }

  Future<bool> _allowed() async {
    final ok = await checkLimit(
      context,
      Limit.offlineScans,
      'Free reads 3 screenshots or passbooks. Pro reads as many as you like.',
    );
    return ok && mounted;
  }

  Future<void> _pickPdf() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      dialogTitle: 'Choose EPF passbook PDFs',
    );
    if (files.isEmpty || !await _allowed()) return;
    await _read(() async {
      final books = <EpfPassbook>[];
      final tmp = await getTemporaryDirectory();
      for (final (n, f) in files.indexed) {
        _say('Reading ${f.name}…');
        var path = f.path;
        File? copy;
        if (path == null) {
          copy = File('${tmp.path}/epf_passbook_$n.pdf');
          await copy.writeAsBytes(await f.readAsBytes(), flush: true);
          path = copy.path;
        }
        try {
          final pages = await PlatformBridge.renderPdf(path);
          books.add(readEpfPassbook(await _ocr(pages, deleteAfter: true)));
        } finally {
          if (copy != null && copy.existsSync()) await copy.delete();
        }
      }
      return books;
    });
  }

  Future<void> _pickShots() async {
    final shots = await ImagePicker().pickMultiImage(
      maxWidth: 2400,
      imageQuality: 95,
    );
    if (shots.isEmpty || !await _allowed()) return;
    await _read(() async {
      _say(
        'Reading ${shots.length == 1 ? 'the screenshot' : '${shots.length} screenshots'}…',
      );
      // Screenshots are pages of one passbook.
      return [
        readEpfPassbook(await _ocr([for (final s in shots) s.path])),
      ];
    });
  }

  void _say(String s) {
    if (mounted) setState(() => _status = s);
  }

  /// Recognises text on each image and returns its lines with their boxes.
  Future<List<OcrLine>> _ocr(
    List<String> images, {
    bool deleteAfter = false,
  }) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final out = <OcrLine>[];
    try {
      for (final (page, path) in images.indexed) {
        final text = await recognizer.processImage(
          InputImage.fromFilePath(path),
        );
        for (final b in text.blocks) {
          for (final l in b.lines) {
            final r = l.boundingBox;
            out.add(
              OcrLine(
                l.text,
                left: r.left,
                top: r.top,
                right: r.right,
                bottom: r.bottom,
                page: page,
              ),
            );
          }
        }
      }
    } finally {
      await recognizer.close();
      if (deleteAfter) {
        for (final p in images) {
          final f = File(p);
          if (f.existsSync()) await f.delete();
        }
      }
    }
    return out;
  }

  Future<void> _read(Future<List<EpfPassbook>> Function() go) async {
    final app = context.appRead;
    setState(() {
      _busy = true;
      _sum = null;
      _status = 'Reading on this phone…';
    });
    try {
      final books = (await go()).where((b) => !b.isEmpty).toList();
      if (books.isEmpty) {
        throw EpfReadError(
          "This doesn't look like an EPF passbook. Use the member passbook from the EPFO website.",
        );
      }
      final sum = summariseEpf(books);
      await app.pro.recordUse(Limit.offlineScans);
      final all = await app.repo.investments();
      _existing = all.where((i) => i.type == epfType).toList();
      final match = _existing
          .where(
            (i) => RegExp(
              r'\b(E?PF|EPFO)\b',
              caseSensitive: false,
            ).hasMatch(i.name),
          )
          .firstOrNull;
      if (!mounted) return;
      setState(() {
        _sum = sum;
        _into = match?.id;
        if (match != null) _name.text = match.name;
        final g = match?.growthPct;
        if (g != null) _growth.text = _pct(g);
        _maturity = sum.maturityMonth ?? match?.maturityMonth;
      });
    } on EpfReadError catch (e) {
      if (mounted) {
        await showMessage(context, "Couldn't read the passbook", e.message);
      }
    } on PdfReadError catch (e) {
      if (mounted) {
        await showMessage(context, "Couldn't open the PDF", e.message);
      }
    } catch (_) {
      if (mounted) {
        await showMessage(
          context,
          "Couldn't read the passbook",
          'Try the PDF from the EPFO website, or clear screenshots of the whole table.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _pct(double v) =>
      v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  double? get _growthPct => double.tryParse(_growth.text.trim());

  Future<void> _save() async {
    final s = _sum!;
    final app = context.appRead;
    final g = _growthPct;
    if (g != null && (g < -50 || g > 50)) {
      await showMessage(
        context,
        'Check the growth',
        'Use a yearly growth between −50 % and 50 %.',
      );
      return;
    }
    final name = _name.text.trim().isEmpty ? 'EPF' : _name.text.trim();
    if (_into == null &&
        !app.pro.isPro &&
        await app.repo.investmentCount() >= freeAllowance[Limit.investments]!) {
      if (mounted) {
        await showPaywall(
          context,
          reason: 'Free covers 3 investments. Pro tracks as many as you have. You can still update one you already have.',
        );
      }
      return;
    }
    await app.repo.applyEpf(
      intoId: _into,
      name: name,
      balance: s.balance,
      invested: s.invested,
      monthly: s.monthly,
      growthPct: g,
      maturityMonth: _maturity,
      note: s.pension > 0
          ? "Pension (EPS) ${inr(s.pension)} isn't counted: it's paid as a monthly pension."
          : '',
      history: s.history(),
    );
    if (!mounted) return;
    showToast(context, 'EPF updated: ${inr(s.balance)}');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final s = _sum;
    return SubPage(
      title: 'EPF passbook',
      children: [
        const SizedBox(height: 8),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Download the member passbook from the EPFO website (one PDF per year), or take screenshots of it. Pick one or more years at once. It’s read on this phone; nothing is sent anywhere.',
                style: AppText.sub(t),
              ),
              const SizedBox(height: 12),
              PrimaryButton(
                'Choose passbook PDFs',
                icon: CupertinoIcons.doc,
                onPressed: _busy ? null : _pickPdf,
              ),
              const SizedBox(height: 10),
              PrimaryButton(
                'Choose screenshots',
                tinted: true,
                icon: CupertinoIcons.photo,
                onPressed: _busy ? null : _pickShots,
              ),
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
        if (s != null && !_busy) ..._preview(context, s),
      ],
    );
  }

  List<Widget> _preview(BuildContext context, EpfSummary s) {
    final t = context.colors;
    String fy(int y) => '$y-${(y + 1) % 100}';
    final years = s.years.isEmpty
        ? ''
        : s.years.length == 1
        ? 'FY ${fy(s.years.first)}'
        : 'FY ${fy(s.years.first)} to ${fy(s.years.last)}';
    final contributions = s.credits
        .where((c) => c.kind == EpfCreditKind.contribution)
        .length;
    final target = _existing.where((i) => i.id == _into).firstOrNull;
    final g = _growthPct;
    final from = currentMonth();
    final months = _maturity != null ? monthsUntil(from, _maturity!) : 120;
    final expected = g == null || months <= 0
        ? null
        : projectValue(
            now: s.balance,
            monthly: s.monthly ?? 0,
            growthPct: g,
            months: months,
          );
    return [
      SectionHeader(
        'What the passbook says${years.isEmpty ? '' : ' · $years'}',
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KvGrid(
              items: [
                ('EPF balance', inr(s.balance), null),
                ('You put in', inr(s.invested), null),
                ('Interest', signedInr(s.interest), t.moneyIn),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              [
                '$contributions monthly ${contributions == 1 ? 'credit' : 'credits'}',
                if (s.monthly != null) 'latest ${inr(s.monthly!)} a month',
                if (s.lastCredit != null) 'last on ${fmtDate(s.lastCredit)}',
              ].join(' · '),
              style: AppText.sub(t),
            ),
            if (s.pension > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Pension (EPS) ${inr(s.pension)} is left out: it’s paid as a monthly pension, not a lump sum.',
                style: AppText.small(t),
              ),
            ],
          ],
        ),
      ),
      const SectionHeader('Save as'),
      Group(
        children: [
          FieldRow(
            label: 'Saves to',
            child: PickerValue(
              text: target == null
                  ? 'New investment'
                  : 'Updates ${target.name}',
              onTap: () async {
                final choices = [
                  'New investment',
                  for (final i in _existing) 'Updates ${i.name}',
                ];
                final cur = target == null ? 0 : _existing.indexOf(target) + 1;
                final i = await pickFromList(
                  context,
                  choices,
                  cur,
                  title: 'Save the EPF balance to',
                );
                if (i == null) return;
                setState(() {
                  _into = i == 0 ? null : _existing[i - 1].id;
                  if (i > 0) _name.text = _existing[i - 1].name;
                });
              },
            ),
          ),
          if (target == null)
            FieldRow(
              label: 'Name',
              child: InlineField(
                controller: _name,
                maxLength: 60,
                semanticLabel: 'Investment name',
              ),
            ),
          FieldRow(
            label: 'Growth a year',
            child: InlineField(
              controller: _growth,
              placeholder: 'e.g. 8.25 %',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  RegExp(r'^\d{0,2}(\.\d{0,2})?'),
                ),
              ],
              maxLength: 5,
              semanticLabel: 'Expected growth a year, percent',
              onChanged: (_) => setState(() {}),
            ),
          ),
          FieldRow(
            label: 'Matures',
            child: MonthField(
              value: _maturity,
              title: 'Maturity month',
              empty: 'No date',
              onChanged: (v) => setState(() => _maturity = v),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
        child: Text(
          [
            if (s.maturityMonth != null) 'Maturity is when you turn 58, from the birth date on the passbook.',
            if (expected != null)
              _maturity != null
                  ? 'Expected about ${inr(expected)} by ${fmtMonth(_maturity)}, if ${inr(s.monthly ?? 0)} keeps coming in each month.'
                  : 'In 10 years: about ${inr(expected)}.',
            'New credits come from your salary, so they only grow this balance and aren’t added to the Log.',
          ].join(' '),
          style: AppText.small(t),
        ),
      ),
      const SizedBox(height: 14),
      PrimaryButton(
        target == null ? 'Save EPF' : 'Update ${target.name}',
        onPressed: _save,
      ),
      const SizedBox(height: 20),
    ];
  }
}
