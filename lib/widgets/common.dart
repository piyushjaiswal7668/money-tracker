/// Shared iOS-style building blocks. Colours always come from AppTheme.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../icons.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/money.dart';

/// White line icon on a rounded-square coloured tile (34×34, 9px corners).
class IconTile extends StatelessWidget {
  const IconTile(this.style, {super.key, this.size = 34, this.semantic});
  final TileStyle style;
  final double size;
  final String? semantic;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semantic,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: style.color,
        borderRadius: BorderRadius.circular(size * 9 / 34),
      ),
      alignment: Alignment.center,
      child: Icon(
        style.icon,
        color: const Color(0xFFFFFFFF),
        size: size * 0.58,
      ),
    ),
  );
}

/// Grey uppercase-ish header above a group.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 8, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: Text(text.toUpperCase(), style: AppText.section(t))),
          ?trailing,
        ],
      ),
    );
  }
}

/// A card with 12px corners.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(12),
        border: t.cardBorder != null
            ? Border.all(color: t.cardBorder!, width: 0.5)
            : null,
      ),
      child: child,
    );
  }
}

/// An inset grouped list: rows separated by hairlines.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.indent = 16});
  final List<Widget> children;
  final double indent;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(left: indent),
            child: Container(height: 0.5, color: t.separator),
          ),
        );
      }
      rows.add(children[i]);
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    );
  }
}

/// A tappable list row.
class RowTile extends StatelessWidget {
  const RowTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.titleStyle,
    this.chevron = false,
  });
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final TextStyle? titleStyle;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return _Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: titleStyle ?? AppText.body(t)),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: AppText.sub(t)),
                      ),
                  ],
                ),
              ),
              // The value on the right may shrink (and wrap) with large text,
              // but never pushes the row off screen.
              if (trailing != null) ...[
                const SizedBox(width: 10),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: trailing,
                  ),
                ),
              ],
              if (chevron) ...[
                const SizedBox(width: 6),
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 17,
                  color: t.secondaryText,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Pressable extends StatefulWidget {
  const _Pressable({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    final t = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: ColoredBox(
        color: _down ? t.fill : const Color(0x00000000),
        child: widget.child,
      ),
    );
  }
}

/// Label on the left, control on the right, 48px tall. Stacks when narrow.
class FieldRow extends StatelessWidget {
  const FieldRow({
    super.key,
    required this.label,
    required this.child,
    this.leading,
  });
  final String label;
  final Widget child;
  final Widget? leading;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 96, maxWidth: 130),
              child: Text(label, style: AppText.body(t)),
            ),
            const SizedBox(width: 8),
            if (leading != null) ...[leading!, const SizedBox(width: 8)],
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

/// A borderless right-aligned text field for [FieldRow].
class InlineField extends StatelessWidget {
  const InlineField({
    super.key,
    required this.controller,
    this.placeholder,
    this.keyboardType,
    this.maxLength = 40,
    this.textAlign = TextAlign.right,
    this.focusNode,
    this.onChanged,
    this.semanticLabel,
    this.inputFormatters,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String? placeholder;
  final TextInputType? keyboardType;
  final int maxLength;
  final TextAlign textAlign;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final String? semanticLabel;
  final List<TextInputFormatter>? inputFormatters;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Semantics(
      label: semanticLabel,
      textField: true,
      child: CupertinoTextField.borderless(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        placeholder: placeholder,
        placeholderStyle: TextStyle(color: t.secondaryText, fontSize: 17),
        style: TextStyle(color: t.text, fontSize: 17),
        textAlign: textAlign,
        keyboardType: keyboardType,
        inputFormatters: [
          LengthLimitingTextInputFormatter(maxLength),
          ...?inputFormatters,
        ],
        padding: const EdgeInsets.symmetric(vertical: 10),
        onChanged: onChanged,
        cursorColor: t.accent,
      ),
    );
  }
}

/// Numeric keyboard with decimals; blocks letters.
const amountKeyboard = TextInputType.numberWithOptions(decimal: true);
final List<TextInputFormatter> amountFormatters = [
  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
];
final List<TextInputFormatter> digitsOnly = [
  FilteringTextInputFormatter.digitsOnly,
];

double? readAmount(String s) {
  final v = parseAmount(s);
  return v == null || v.isNaN ? null : v;
}

/// The value on the right of a row that opens a picker.
class PickerValue extends StatelessWidget {
  const PickerValue({
    super.key,
    required this.text,
    required this.onTap,
    this.semanticLabel,
  });
  final String text;
  final VoidCallback onTap;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.right,
                  style: TextStyle(color: t.accentText, fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_up_chevron_down,
                size: 15,
                color: t.accentText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A Cupertino wheel picker in a bottom sheet. Returns the chosen index.
Future<int?> pickFromList(
  BuildContext context,
  List<String> items,
  int selected, {
  String? title,
}) {
  var index = selected.clamp(0, items.isEmpty ? 0 : items.length - 1);
  final t = context.colors;
  return showCupertinoModalPopup<int>(
    context: context,
    builder: (ctx) => t.wrap(
      Container(
        height: 300,
        color: t.card,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              _SheetBar(
                title: title,
                onDone: () => Navigator.of(ctx).pop(index),
              ),
              Expanded(
                child: CupertinoPicker(
                  itemExtent: 38,
                  backgroundColor: t.card,
                  scrollController: FixedExtentScrollController(
                    initialItem: index,
                  ),
                  onSelectedItemChanged: (i) => index = i,
                  children: [
                    for (final s in items)
                      Center(
                        child: Text(
                          s,
                          style: TextStyle(color: t.text, fontSize: 19),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A Cupertino date (or month) picker in a bottom sheet.
Future<DateTime?> pickDate(
  BuildContext context,
  DateTime initial, {
  bool monthOnly = false,
  String? title,
  DateTime? min,
  DateTime? max,
}) {
  var value = initial;
  final t = context.colors;
  return showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (ctx) => t.wrap(
      Container(
        height: 320,
        color: t.card,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              _SheetBar(
                title: title,
                onDone: () => Navigator.of(ctx).pop(value),
              ),
              Expanded(
                child: CupertinoTheme(
                  data: CupertinoThemeData(
                    brightness: t.brightness,
                    textTheme: CupertinoTextThemeData(
                      dateTimePickerTextStyle: TextStyle(
                        color: t.text,
                        fontSize: 20,
                      ),
                    ),
                  ),
                  child: CupertinoDatePicker(
                    mode: monthOnly
                        ? CupertinoDatePickerMode.monthYear
                        : CupertinoDatePickerMode.date,
                    initialDateTime: initial,
                    minimumDate: min ?? DateTime(2000),
                    maximumDate: max ?? DateTime(2100),
                    backgroundColor: t.card,
                    onDateTimeChanged: (d) => value = d,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SheetBar extends StatelessWidget {
  const _SheetBar({this.title, required this.onDone});
  final String? title;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.separator, width: 0.5)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              title ?? '',
              style: AppText.title(t),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          CupertinoButton(
            onPressed: onDone,
            child: Text(
              'Done',
              style: TextStyle(
                color: t.accentText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-width filled button.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.tinted = false,
    this.destructive = false,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool tinted;
  final bool destructive;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final bg = destructive ? t.outWash : (tinted ? t.accentWash : t.accent);
    final fg = destructive ? t.moneyOut : (tinted ? t.accentText : t.onAccent);
    return SizedBox(
      width: double.infinity,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        color: bg,
        disabledColor: t.fill,
        borderRadius: BorderRadius.circular(12),
        onPressed: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                color: onPressed == null ? t.secondaryText : fg,
                size: 20,
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: onPressed == null ? t.secondaryText : fg,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small rounded button for card actions.
class SmallButton extends StatelessWidget {
  const SmallButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.filled = false,
    this.destructive = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool destructive;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final bg = destructive ? t.outWash : (filled ? t.accent : t.accentWash);
    final fg = destructive ? t.moneyOut : (filled ? t.onAccent : t.accentText);
    return CupertinoButton(
      minimumSize: const Size(34, 34),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      color: bg,
      borderRadius: BorderRadius.circular(99),
      onPressed: onPressed,
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Status pill.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.kind = PillKind.info});
  final String text;
  final PillKind kind;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final (bg, fg) = switch (kind) {
      PillKind.info => (t.accentWash, t.accentText),
      PillKind.bad => (t.outWash, t.moneyOut),
      PillKind.good => (t.inWash, t.moneyIn),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: fg,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

enum PillKind { info, bad, good }

/// A thin animated progress bar.
class ProgressBar extends StatelessWidget {
  const ProgressBar(this.value, {super.key, this.color, this.height = 6});
  final double value;
  final Color? color;
  final double height;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Container(
        height: height,
        color: t.fill,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: v),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (_, x, _) => FractionallySizedBox(
            widthFactor: x,
            child: Container(color: color ?? t.moneyIn),
          ),
        ),
      ),
    );
  }
}

/// A ₹ amount that counts up when it changes.
class CountUp extends StatelessWidget {
  const CountUp(
    this.value, {
    super.key,
    required this.style,
    this.signed = false,
  });
  final double value;
  final TextStyle style;
  final bool signed;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value),
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text(
      signed ? signedInr(v) : inr(v),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

/// One-line explanation and a button, for empty lists.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: t.secondaryText, fontSize: 15),
          ),
          if (action != null) ...[
            const SizedBox(height: 10),
            SmallButton(action!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

/// A one-time tip shown on a tab's first visit.
class TipCard extends StatelessWidget {
  const TipCard({super.key, required this.tab, required this.text});
  final String tab;
  final String text;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    if (app.tipSeen(tab)) return const SizedBox.shrink();
    final t = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        decoration: BoxDecoration(
          color: t.accentWash,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.lightbulb, color: t.accentText, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: TextStyle(color: t.text, fontSize: 15)),
            ),
            CupertinoButton(
              padding: const EdgeInsets.all(8),
              minimumSize: const Size(36, 36),
              onPressed: () => app.markTipSeen(tab),
              child: Semantics(
                label: 'Dismiss tip',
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

/// Asks to confirm. Returns true if confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String action = 'Delete',
  bool destructive = true,
}) async {
  final t = context.colors;
  final r = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => t.wrap(
      CupertinoTheme(
        data: t.cupertino(),
        child: CupertinoAlertDialog(
          title: Text(title),
          content: message != null ? Text(message) : null,
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDestructiveAction: destructive,
              isDefaultAction: !destructive,
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ),
    ),
  );
  return r ?? false;
}

/// A simple message dialog.
Future<void> showMessage(
  BuildContext context,
  String title, [
  String? message,
]) {
  final t = context.colors;
  return showCupertinoDialog<void>(
    context: context,
    builder: (ctx) => t.wrap(
      CupertinoTheme(
        data: t.cupertino(),
        child: CupertinoAlertDialog(
          title: Text(title),
          content: message != null ? Text(message) : null,
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Asks for an amount in a small sheet. Returns null if cancelled.
Future<double?> askAmount(
  BuildContext context, {
  required String title,
  String? message,
  double? initial,
  String action = 'Save',
  bool allowZero = false,
}) async {
  final t = context.colors;
  final ctrl = TextEditingController(
    text: initial != null && initial > 0 ? _plain(initial) : '',
  );
  String? error;
  final r = await showCupertinoDialog<double>(
    context: context,
    builder: (ctx) => t.wrap(
      CupertinoTheme(
        data: t.cupertino(),
        child: StatefulBuilder(
          builder: (ctx, set) => CupertinoAlertDialog(
            title: Text(title),
            content: Column(
              children: [
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(message),
                  ),
                CupertinoTextField(
                  controller: ctrl,
                  autofocus: true,
                  keyboardType: amountKeyboard,
                  inputFormatters: amountFormatters,
                  prefix: const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Text('₹'),
                  ),
                  placeholder: '0',
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      error!,
                      style: TextStyle(color: t.moneyOut, fontSize: 13),
                    ),
                  ),
              ],
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () {
                  final v = readAmount(ctrl.text);
                  if (v == null || v < 0 || (!allowZero && v == 0)) {
                    set(() => error = 'Enter an amount greater than ₹0.');
                    return;
                  }
                  Navigator.of(ctx).pop(v);
                },
                child: Text(action),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  ctrl.dispose();
  return r;
}

String _plain(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
String plainAmount(double? v) => v == null ? '' : _plain(v);

/// A short confirmation that fades away at the top of the screen.
void showToast(BuildContext context, String text) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final t = context.colors;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: 16,
      right: 16,
      top: MediaQuery.of(ctx).padding.top + 8,
      child: IgnorePointer(
        child: _ToastBody(text: text, theme: t, onDone: () => entry.remove()),
      ),
    ),
  );
  overlay.insert(entry);
}

class _ToastBody extends StatefulWidget {
  const _ToastBody({
    required this.text,
    required this.theme,
    required this.onDone,
  });
  final String text;
  final AppTheme theme;
  final VoidCallback onDone;
  @override
  State<_ToastBody> createState() => _ToastBodyState();
}

class _ToastBodyState extends State<_ToastBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  @override
  void initState() {
    super.initState();
    _c.forward();
    Future<void>.delayed(const Duration(milliseconds: 2600), () async {
      if (!mounted) return;
      await _c.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return FadeTransition(
      opacity: _c,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: t.isDark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 16,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          widget.text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 15,
            fontWeight: FontWeight.w500,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

/// Swipe left to delete, with a confirmation.
class SwipeToDelete extends StatefulWidget {
  const SwipeToDelete({
    super.key,
    required this.itemKey,
    required this.child,
    required this.onDelete,
    required this.confirmTitle,
    this.confirmMessage,
  });
  final Key itemKey;
  final Widget child;
  final Future<void> Function() onDelete;
  final String confirmTitle;
  final String? confirmMessage;
  @override
  State<SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<SwipeToDelete> {
  /// Set once the swipe is confirmed, so the row leaves the tree right away
  /// instead of waiting for the list to reload (a dismissed Dismissible must
  /// not stay in the tree).
  bool _gone = false;

  Future<void> _delete() async {
    setState(() => _gone = true);
    try {
      await widget.onDelete();
    } catch (e) {
      if (!mounted) return;
      setState(() => _gone = false);
      await showMessage(
        context,
        "Couldn't delete",
        e is ValidationException ? e.message : 'Please try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final t = context.colors;
    return Dismissible(
      key: widget.itemKey,
      direction: DismissDirection.endToStart,
      background: Container(
        color: t.moneyOut,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.trash, color: Color(0xFFFFFFFF)),
            SizedBox(width: 6),
            Text(
              'Delete',
              style: TextStyle(
                color: Color(0xFFFFFFFF),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      confirmDismiss: (_) => confirm(
        context,
        title: widget.confirmTitle,
        message: widget.confirmMessage,
      ),
      onDismissed: (_) => _delete(),
      child: widget.child,
    );
  }
}

/// Standard page: large title, scrolling content, theme background.
class TabPage extends StatelessWidget {
  const TabPage({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.leading,
    this.controller,
  });
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final Widget? leading;
  final ScrollController? controller;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return CupertinoPageScaffold(
      backgroundColor: t.background,
      child: CustomScrollView(
        controller: controller,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(title),
            trailing: trailing,
            leading: leading,
            backgroundColor: t.background.withValues(alpha: 0.92),
            border: null,
          ),
          SliverSafeArea(
            top: false,
            sliver: SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              sliver: SliverList(delegate: SliverChildListDelegate(children)),
            ),
          ),
        ],
      ),
    );
  }
}

/// A pushed page with a normal nav bar (forms, settings sub-pages).
class SubPage extends StatelessWidget {
  const SubPage({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.leading,
    this.previousTitle,
  });
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final Widget? leading;
  final String? previousTitle;
  @override
  Widget build(BuildContext context) {
    final t = context.colors;
    return CupertinoPageScaffold(
      backgroundColor: t.background,
      navigationBar: CupertinoNavigationBar(
        middle: Text(title, overflow: TextOverflow.ellipsis),
        trailing: trailing,
        leading: leading,
        previousPageTitle: previousTitle,
        backgroundColor: t.card.withValues(alpha: 0.94),
      ),
      child: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: children,
        ),
      ),
    );
  }
}

/// Pushes [page] themed like the app.
Future<T?> pushPage<T>(
  BuildContext context,
  Widget page, {
  bool fullscreen = false,
}) => Navigator.of(context).push<T>(
  CupertinoPageRoute<T>(fullscreenDialog: fullscreen, builder: (_) => page),
);

/// Text for an error a user can act on.
String errorText(Object e) {
  final s = e.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}
