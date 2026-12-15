/// A tiny text-only PDF writer (Helvetica, A4) for month reports, so no PDF
/// package is needed. Characters outside Latin-1 are replaced ("₹" → "Rs.").
library;

import 'dart:convert';
import 'dart:typed_data';

class PdfLine {
  const PdfLine(
    this.text, {
    this.size = 11,
    this.bold = false,
    this.right,
    this.gap = 4,
    this.grey = false,
  });
  final String text;
  final double size;
  final bool bold;
  final String? right; // right-aligned text on the same line
  final double gap; // space after
  final bool grey;
}

String _latin1(String s) {
  final b = StringBuffer();
  for (final r
      in s
          .replaceAll('₹', 'Rs.')
          .replaceAll('−', '-')
          .replaceAll('–', '-')
          .replaceAll('·', '-')
          .runes) {
    b.writeCharCode(r < 256 ? r : 0x3F);
  }
  return b.toString();
}

String _esc(String s) =>
    _latin1(s)
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)');

/// Rough Helvetica width (points) for right alignment.
double _width(String s, double size, bool bold) =>
    _latin1(s).length * size * (bold ? 0.56 : 0.52);

Uint8List buildPdf(List<PdfLine> lines) {
  const pageW = 595.0, pageH = 842.0, margin = 48.0;
  final pages = <String>[];
  var buf = StringBuffer();
  var y = pageH - margin;
  for (final l in lines) {
    if (y - l.size < margin) {
      pages.add(buf.toString());
      buf = StringBuffer();
      y = pageH - margin;
    }
    y -= l.size;
    final font = l.bold ? '/F2' : '/F1';
    final colour = l.grey ? '0.4 0.4 0.4 rg' : '0 0 0 rg';
    buf.writeln(
      'BT $colour $font ${l.size} Tf $margin ${y.toStringAsFixed(1)} Td (${_esc(l.text)}) Tj ET',
    );
    if (l.right != null) {
      final x = pageW - margin - _width(l.right!, l.size, l.bold);
      buf.writeln(
        'BT $colour $font ${l.size} Tf ${x.toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td (${_esc(l.right!)}) Tj ET',
      );
    }
    y -= l.gap;
  }
  pages.add(buf.toString());

  final objects = <String>[];
  // 1 catalog, 2 pages, 3 font regular, 4 font bold, then (page, content) pairs.
  final pageIds = [for (var i = 0; i < pages.length; i++) 5 + i * 2];
  objects.add('<< /Type /Catalog /Pages 2 0 R >>');
  objects.add(
    '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pages.length} >>',
  );
  objects.add(
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
  );
  objects.add(
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
  );
  for (var i = 0; i < pages.length; i++) {
    final content = latin1.encode(pages[i]);
    objects.add(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageW $pageH] '
      '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${pageIds[i] + 1} 0 R >>',
    );
    objects.add(
      '<< /Length ${content.length} >>\nstream\n${pages[i]}endstream',
    );
  }

  final out = BytesBuilder();
  final offsets = <int>[];
  void write(String s) => out.add(latin1.encode(s));
  write('%PDF-1.4\n');
  for (var i = 0; i < objects.length; i++) {
    offsets.add(out.length);
    write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = out.length;
  write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
  );
  return out.toBytes();
}
