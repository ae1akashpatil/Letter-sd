import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/letter_model.dart';

class GeminiService {
  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  static String _mimeForPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.m4a') || lower.endsWith('.mp4')) return 'audio/mp4';
    if (lower.endsWith('.aac')) return 'audio/aac';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.mp3')) return 'audio/mp3';
    return 'application/octet-stream';
  }

  static Future<LetterDraft> generateLetter({
    required String apiKey,
    required String model,
    required LetterheadConfig letterhead,
    required String letterType,
    required String language,
    required String tone,
    required String typedNotes,
    String? audioPath,
    List<String> refFilePaths = const [],
    LetterDraft? existingLetter,
    String? refinementInstruction,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('Krupaya Settings tab madhe Gemini API Key enter kara.');
    }

    const systemPrompt = '''
You are an expert Indian Government & Official Correspondence Drafting Officer (especially Maharashtra Govt / PWD / Office Marathi & English).
Listen carefully to the user's attached voice note (if any) and read all attached reference documents (extracting exact Outward/Reference Numbers, Dates, Subject, Amounts, Names).
Draft a complete, formal, ready-to-sign official letter.

RULES:
1. Return ONLY a valid JSON object matching the exact schema below.
2. If language is 'Marathi (Devanagari)', write clean, authentic, contemporary Maharashtra administrative Marathi (Unicode Devanagari).
3. If language is 'English', write formal Indian Official English (use ₹, Lakhs/Crores, DD/MM/YYYY dates).
4. Extract exact reference numbers & dates from attached PDFs/photos into 'sandarbha'.
5. Include clean transcription of the voice audio in 'transcript'.
6. Separate paragraphs with blank lines (\\n\\n).

REQUIRED JSON SCHEMA:
{
  "transcript": "Transcription of user voice note or empty string",
  "jaavak_kramank": "Outward / Letter No.",
  "dinank": "DD/MM/YYYY",
  "prati": "Recipient address block",
  "vishay": "Formal subject line",
  "sandarbha": "Numbered references or empty string",
  "mahoday": "Salutation (महोदय, / Sir,)",
  "body": "Complete formal body paragraphs",
  "aapla_vishwasu": "Sign-off & Officer designation block",
  "pratilipi": "Copy To / प्रत माहितीसाठी block or empty string"
}
''';

    final List<Map<String, dynamic>> parts = [];

    if (refinementInstruction != null &&
        refinementInstruction.trim().isNotEmpty &&
        existingLetter != null) {
      parts.add({
        'text': '''REFINE THE EXISTING LETTER based on the user's instruction.
Target Language: $language
Letter Type: $letterType
Tone: $tone
Office Details: ${jsonEncode(letterhead.toJson())}
CURRENT LETTER:
${jsonEncode(existingLetter.toJson())}

USER EDIT INSTRUCTION:
$refinementInstruction'''
      });
    } else {
      parts.add({
        'text': '''Draft an official document with these details:
- Document Type: $letterType
- Output Language: $language
- Tone: $tone
- Office Letterhead Details: ${jsonEncode(letterhead.toJson())}
- User Typed Notes: ${typedNotes.isEmpty ? '(See voice recording / reference documents)' : typedNotes}'''
      });
    }

    if (audioPath != null && File(audioPath).existsSync()) {
      final bytes = await File(audioPath).readAsBytes();
      parts.add({
        'text':
            'Attached Voice Instruction from User (listen carefully and draft letter directly):'
      });
      parts.add({
        'inlineData': {
          'mimeType': _mimeForPath(audioPath),
          'data': base64Encode(bytes),
        }
      });
    }

    for (final p in refFilePaths) {
      final f = File(p);
      if (!f.existsSync()) continue;
      final name = p.split(Platform.pathSeparator).last;
      if (p.toLowerCase().endsWith('.txt')) {
        final content = await f.readAsString();
        parts.add({'text': 'Reference Text ($name):\n$content'});
      } else {
        final bytes = await f.readAsBytes();
        if (bytes.length > 18 * 1024 * 1024) {
          throw Exception('File $name 18 MB peksha mothi ahe.');
        }
        parts.add({'text': 'Attached Reference Document ($name):'});
        parts.add({
          'inlineData': {
            'mimeType': _mimeForPath(p),
            'data': base64Encode(bytes),
          }
        });
      }
    }

    final payload = {
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt}
        ]
      },
      'contents': [
        {'role': 'user', 'parts': parts}
      ],
      'generationConfig': {
        'temperature': 0.3,
        'responseMimeType': 'application/json',
      },
    };

    final uri = Uri.parse('$_baseUrl/$model:generateContent?key=${apiKey.trim()}');
    final resp = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 150));

    if (resp.statusCode != 200) {
      String msg = resp.body;
      try {
        final err = jsonDecode(resp.body);
        msg = err['error']?['message']?.toString() ?? resp.body;
      } catch (_) {}
      throw Exception('Gemini API Error (${resp.statusCode}): $msg');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    String rawText =
        decoded['candidates'][0]['content']['parts'][0]['text'].toString().trim();

    if (rawText.startsWith('```')) {
      final idx = rawText.indexOf('\n');
      if (idx != -1) rawText = rawText.substring(idx + 1);
      if (rawText.endsWith('```')) {
        rawText = rawText.substring(0, rawText.length - 3);
      }
    }

    final jsonMap = jsonDecode(rawText.trim()) as Map<String, dynamic>;
    final now = DateTime.now();
    jsonMap['saved_at'] =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    return LetterDraft.fromJson(jsonMap);
  }
}
