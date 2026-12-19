import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/letter_model.dart';

class HtmlPrinter {
  static const _channel = MethodChannel('com.patrasetu/print');

  static String _esc(String s) {
    return const HtmlEscape().convert(s).replaceAll('\n', '<br>');
  }

  static String buildHtml(LetterDraft letter, LetterheadConfig lh) {
    final isMarathi = RegExp(r'[\u0900-\u097F]')
        .hasMatch(letter.vishay + letter.body);
    final v = letter.vishay.trim();
    final s = letter.sandarbha.trim();
    final subPrefix = (v.startsWith('विषय') || v.toLowerCase().startsWith('subject'))
        ? ''
        : (isMarathi ? 'विषय :- ' : 'Subject: ');
    final refPrefix = (s.startsWith('संदर्भ') || s.toLowerCase().startsWith('ref'))
        ? ''
        : (isMarathi ? 'संदर्भ :- ' : 'Ref: ');

    final bodyHtml = letter.body
        .split('\n\n')
        .where((p) => p.trim().isNotEmpty)
        .map((p) => '<p class="body-p">${_esc(p.trim())}</p>')
        .join('\n');

    final meta = [lh.address.trim(), lh.contact.trim()]
        .where((e) => e.isNotEmpty)
        .join(' | ');

    return '''<!DOCTYPE html>
<html lang="mr">
<head>
<meta charset="UTF-8">
<style>
  @page { size: A4; margin: 18mm 18mm 18mm 22mm; }
  body { font-family: 'Noto Sans Devanagari', sans-serif; font-size: 11pt; line-height: 1.55; color: #0f172a; }
  .header { text-align: center; border-bottom: 3px double #1e3a5f; padding-bottom: 8px; margin-bottom: 14px; }
  .dept { font-size: 12.5pt; font-weight: 700; color: #1e3a5f; }
  .office { font-size: 13.5pt; font-weight: 700; margin-top: 2px; }
  .meta { font-size: 9pt; color: #475569; margin-top: 3px; }
  .top-row { display: flex; justify-content: space-between; font-weight: 600; margin-bottom: 14px; }
  .prati { margin-bottom: 12px; }
  .sub-ref { margin-left: 24px; margin-bottom: 8px; }
  .vishay { font-weight: 700; }
  .mahoday { margin: 12px 0 8px 0; }
  .body-p { text-align: justify; text-indent: 30px; margin: 0 0 10px 0; }
  .sign { margin-top: 32px; text-align: right; font-weight: 700; }
  .cc { margin-top: 22px; font-size: 10pt; border-top: 1px dashed #cbd5e1; padding-top: 10px; }
</style>
</head>
<body>
  <div class="header">
    <div class="dept">${_esc(lh.department)}</div>
    <div class="office">${_esc(lh.officeName)}</div>
    <div class="meta">${_esc(meta)}</div>
  </div>
  <div class="top-row">
    <div>${_esc(letter.jaavakKramank)}</div>
    <div>${_esc(letter.dinank)}</div>
  </div>
  <div class="prati">${_esc(letter.prati)}</div>
  ${v.isNotEmpty ? '<div class="sub-ref vishay">$subPrefix${_esc(v)}</div>' : ''}
  ${s.isNotEmpty ? '<div class="sub-ref"><b>$refPrefix</b>${_esc(s)}</div>' : ''}
  <div class="mahoday">${_esc(letter.mahoday)}</div>
  $bodyHtml
  <div class="sign">${_esc(letter.aaplaVishwasu)}</div>
  ${letter.pratilipi.trim().isNotEmpty ? '<div class="cc">${_esc(letter.pratilipi)}</div>' : ''}
</body>
</html>''';
  }

  /// Opens Android's native Print / Save as PDF dialog using Chromium WebView
  /// so Marathi Devanagari renders 100% cleanly without broken matras.
  static Future<void> printOrSavePdf(
      LetterDraft letter, LetterheadConfig lh) async {
    final html = buildHtml(letter, lh);
    await _channel.invokeMethod('printHtml', {
      'html': html,
      'jobName': 'PatraSetu_Official_Letter',
    });
  }
}
