import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import '../models/letter_model.dart';

/// Pure-Dart genuine MS Word (.docx) generator with full UTF-8 Marathi Devanagari support.
class DocxGenerator {
  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _p(
    String text, {
    String align = 'left',
    bool bold = false,
    int sizeHalfPt = 22,
    int spaceBefore = 60,
    int spaceAfter = 120,
    int leftIndent = 0,
    int firstLine = 0,
    bool bottomBorder = false,
  }) {
    final lines = text.split('\n');
    final runs = <String>[];
    for (int i = 0; i < lines.length; i++) {
      final escaped = _xmlEscape(lines[i]);
      final br = i < lines.length - 1 ? '<w:br/>' : '';
      runs.add(
        '<w:r><w:rPr>'
        '<w:rFonts w:ascii="Nirmala UI" w:hAnsi="Nirmala UI" w:cs="Nirmala UI"/>'
        '${bold ? '<w:b/><w:bCs/>' : ''}'
        '<w:sz w:val="$sizeHalfPt"/><w:szCs w:val="$sizeHalfPt"/>'
        '</w:rPr><w:t xml:space="preserve">$escaped</w:t>$br</w:r>',
      );
    }
    final borderXml = bottomBorder
        ? '<w:pBdr><w:bottom w:val="double" w:sz="12" w:space="4" w:color="1E3A5F"/></w:pBdr>'
        : '';
    final indXml = (leftIndent > 0 || firstLine > 0)
        ? '<w:ind w:left="$leftIndent" w:firstLine="$firstLine"/>'
        : '';

    return '<w:p><w:pPr>'
        '<w:jc w:val="$align"/>'
        '<w:spacing w:before="$spaceBefore" w:after="$spaceAfter" w:line="300" w:lineRule="auto"/>'
        '$indXml$borderXml'
        '</w:pPr>${runs.join()}</w:p>';
  }

  static Future<String> generateDocxFile(
      LetterDraft letter, LetterheadConfig lh) async {
    final bodyParts = <String>[];

    if (lh.department.trim().isNotEmpty) {
      bodyParts.add(_p(lh.department.trim(),
          align: 'center', bold: true, sizeHalfPt: 26, spaceAfter: 40));
    }
    if (lh.officeName.trim().isNotEmpty) {
      bodyParts.add(_p(lh.officeName.trim(),
          align: 'center', bold: true, sizeHalfPt: 28, spaceAfter: 40));
    }
    final meta = [lh.address.trim(), lh.contact.trim()]
        .where((e) => e.isNotEmpty)
        .join(' | ');
    if (meta.isNotEmpty) {
      bodyParts.add(_p(meta,
          align: 'center',
          sizeHalfPt: 18,
          spaceAfter: 180,
          bottomBorder: true));
    }

    // Outward No & Date Line
    final topInfo =
        '${letter.jaavakKramank.trim()}          ${letter.dinank.trim()}';
    if (topInfo.trim().isNotEmpty) {
      bodyParts.add(_p(topInfo.trim(),
          align: 'both', bold: true, sizeHalfPt: 21, spaceBefore: 120));
    }

    if (letter.prati.trim().isNotEmpty) {
      bodyParts.add(_p(letter.prati.trim(), spaceBefore: 100, spaceAfter: 140));
    }

    final isMarathi = RegExp(r'[\u0900-\u097F]')
        .hasMatch(letter.vishay + letter.body);

    if (letter.vishay.trim().isNotEmpty) {
      final v = letter.vishay.trim();
      final prefix = (v.startsWith('विषय') || v.toLowerCase().startsWith('subject'))
          ? ''
          : (isMarathi ? 'विषय :- ' : 'Subject: ');
      bodyParts.add(_p('$prefix$v',
          bold: true, leftIndent: 480, spaceBefore: 60, spaceAfter: 80));
    }

    if (letter.sandarbha.trim().isNotEmpty) {
      final s = letter.sandarbha.trim();
      final prefix = (s.startsWith('संदर्भ') || s.toLowerCase().startsWith('ref'))
          ? ''
          : (isMarathi ? 'संदर्भ :- ' : 'Ref: ');
      bodyParts.add(_p('$prefix$s',
          sizeHalfPt: 21, leftIndent: 480, spaceBefore: 20, spaceAfter: 160));
    }

    if (letter.mahoday.trim().isNotEmpty) {
      bodyParts.add(_p(letter.mahoday.trim(), spaceBefore: 80, spaceAfter: 100));
    }

    for (final para in letter.body.split('\n\n')) {
      final clean = para.trim();
      if (clean.isEmpty) continue;
      bodyParts.add(_p(clean,
          align: 'both', firstLine: 560, spaceBefore: 40, spaceAfter: 140));
    }

    if (letter.aaplaVishwasu.trim().isNotEmpty) {
      bodyParts.add(_p(letter.aaplaVishwasu.trim(),
          align: 'right', bold: true, spaceBefore: 380, spaceAfter: 200));
    }

    if (letter.pratilipi.trim().isNotEmpty) {
      bodyParts.add(_p(letter.pratilipi.trim(),
          sizeHalfPt: 20, spaceBefore: 220, spaceAfter: 100));
    }

    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    ${bodyParts.join('\n')}
    <w:sectPr>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1080" w:right="1152" w:bottom="1080" w:left="1440"/>
    </w:sectPr>
  </w:body>
</w:document>''';

    const contentTypesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';

    const relsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

    final archive = Archive();
    void addStr(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    addStr('[Content_Types].xml', contentTypesXml);
    addStr('_rels/.rels', relsXml);
    addStr('word/document.xml', documentXml);

    final encodedZip = ZipEncoder().encode(archive);
    if (encodedZip == null) {
      throw Exception('DOCX zip creation failed.');
    }

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final outPath = '${dir.path}/PatraSetu_Letter_$ts.docx';
    await File(outPath).writeAsBytes(encodedZip, flush: true);
    return outPath;
  }
}
