import 'dart:convert';
import 'dart:typed_data';

import '../import_export/safe_inflate.dart' show deflateBytes;

/// A very small PDF writer: every page is one picture (A4).
/// So that Bangla conjuncts look right, pages are drawn with the app's own fonts
/// and then placed in the PDF as pictures. No outside library is needed.
class PdfPageImage {
  PdfPageImage({required this.width, required this.height, required this.rgbDeflated});
  final int width;
  final int height;

  /// RGB (3 bytes per pixel), zlib compressed
  final List<int> rgbDeflated;

  /// A compressed page from RGBA bytes (alpha dropped).
  factory PdfPageImage.fromRgba(Uint8List rgba, int width, int height) {
    final rgb = Uint8List(width * height * 3);
    for (var i = 0, j = 0; i < rgba.length; i += 4, j += 3) {
      rgb[j] = rgba[i];
      rgb[j + 1] = rgba[i + 1];
      rgb[j + 2] = rgba[i + 2];
    }
    return PdfPageImage(width: width, height: height, rgbDeflated: deflateBytes(rgb));
  }
}

const double a4Width = 595.28;
const double a4Height = 841.89;

Uint8List buildPdf(List<PdfPageImage> pages, {String title = 'Halal Hisab report'}) {
  final out = BytesBuilder(copy: false);
  final offsets = <int, int>{};
  void w(String s) => out.add(latin1.encode(s));

  w('%PDF-1.4\n');
  out.add([0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

  void begin(int n) {
    offsets[n] = out.length;
    w('$n 0 obj\n');
  }

  final n = pages.length;
  final pageIds = [for (var i = 0; i < n; i++) 4 + i * 3];
  final infoId = 3;

  begin(1);
  w('<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
  begin(2);
  w('<< /Type /Pages /Count $n /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] >>\nendobj\n');
  begin(infoId);
  w('<< /Title (${_pdfString(title)}) /Producer (Halal Hisab) >>\nendobj\n');

  for (var i = 0; i < n; i++) {
    final p = pages[i];
    final pageId = pageIds[i];
    final contentId = pageId + 1;
    final imageId = pageId + 2;
    begin(pageId);
    w(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $a4Width $a4Height] '
      '/Resources << /XObject << /Im0 $imageId 0 R >> >> /Contents $contentId 0 R >>\nendobj\n',
    );
    final content = 'q $a4Width 0 0 $a4Height 0 0 cm /Im0 Do Q';
    begin(contentId);
    w('<< /Length ${content.length} >>\nstream\n$content\nendstream\nendobj\n');
    begin(imageId);
    w(
      '<< /Type /XObject /Subtype /Image /Width ${p.width} /Height ${p.height} '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${p.rgbDeflated.length} >>\nstream\n',
    );
    out.add(p.rgbDeflated);
    w('\nendstream\nendobj\n');
  }

  final total = 4 + n * 3;
  final xref = out.length;
  w('xref\n0 $total\n0000000000 65535 f \n');
  for (var id = 1; id < total; id++) {
    w('${(offsets[id] ?? 0).toString().padLeft(10, '0')} 00000 n \n');
  }
  w('trailer\n<< /Size $total /Root 1 0 R /Info $infoId 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.toBytes();
}

String _pdfString(String s) {
  final ascii = s.codeUnits.where((c) => c >= 32 && c < 127).map((c) => String.fromCharCode(c)).join();
  return ascii.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');
}
