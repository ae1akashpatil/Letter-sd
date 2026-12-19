import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/letter_model.dart';
import 'services/docx_generator.dart';
import 'services/gemini_service.dart';
import 'services/html_printer.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PatraSetuMobileApp());
}

class PatraSetuMobileApp extends StatelessWidget {
  const PatraSetuMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PatraSetu AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E3A8A),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;

  // Settings
  String _apiKey = '';
  String _model = 'gemini-2.5-flash';
  LetterheadConfig _letterhead = LetterheadConfig();
  List<LetterDraft> _history = [];

  // Voice Recorder
  final AudioRecorder _recorder = AudioRecorder();
  bool _isRecording = false;
  int _recordSec = 0;
  Timer? _timer;
  String? _audioPath;

  // Compose Inputs
  final List<String> _refPaths = [];
  String _letterType = 'Shaskiya Patra (Official Letter)';
  String _language = 'Marathi (Devanagari)';
  String _tone = 'Formal Administrative';
  final _notesCtrl = TextEditingController();
  final _refineCtrl = TextEditingController();
  bool _isLoading = false;

  // In-App Letter Editor Controllers
  final _jaavakCtrl = TextEditingController();
  final _dinankCtrl = TextEditingController();
  final _pratiCtrl = TextEditingController();
  final _vishayCtrl = TextEditingController();
  final _sandarbhaCtrl = TextEditingController();
  final _mahodayCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _signCtrl = TextEditingController();
  final _pratilipiCtrl = TextEditingController();
  String _lastTranscript = '';

  // Settings Controllers
  final _apiKeyCtrl = TextEditingController();
  final _deptCtrl = TextEditingController();
  final _officeCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _prefixCtrl = TextEditingController();
  final _officerCtrl = TextEditingController();
  final _desgCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dinankCtrl.text =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    _loadPrefs();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _apiKey = prefs.getString('gemini_api_key') ?? '';
      _model = prefs.getString('gemini_model') ?? 'gemini-2.5-flash';
      final lhRaw = prefs.getString('letterhead_json');
      if (lhRaw != null && lhRaw.isNotEmpty) {
        _letterhead = LetterheadConfig.decode(lhRaw);
      }
      final histRaw = prefs.getString('letter_history');
      if (histRaw != null && histRaw.isNotEmpty) {
        final list = jsonDecode(histRaw) as List<dynamic>;
        _history = list
            .map((e) => LetterDraft.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      _syncSettingsControllers();
      _jaavakCtrl.text = _letterhead.outwardPrefix;
    });
  }

  void _syncSettingsControllers() {
    _apiKeyCtrl.text = _apiKey;
    _deptCtrl.text = _letterhead.department;
    _officeCtrl.text = _letterhead.officeName;
    _addrCtrl.text = _letterhead.address;
    _contactCtrl.text = _letterhead.contact;
    _prefixCtrl.text = _letterhead.outwardPrefix;
    _officerCtrl.text = _letterhead.officerName;
    _desgCtrl.text = _letterhead.designation;
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _apiKey = _apiKeyCtrl.text.trim();
    _letterhead = LetterheadConfig(
      department: _deptCtrl.text.trim(),
      officeName: _officeCtrl.text.trim(),
      address: _addrCtrl.text.trim(),
      contact: _contactCtrl.text.trim(),
      outwardPrefix: _prefixCtrl.text.trim(),
      officerName: _officerCtrl.text.trim(),
      designation: _desgCtrl.text.trim(),
    );
    await prefs.setString('gemini_api_key', _apiKey);
    await prefs.setString('gemini_model', _model);
    await prefs.setString('letterhead_json', _letterhead.encode());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settings & Letterhead save zale!')),
      );
    }
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = _history.take(40).map((e) => e.toJson()).toList();
    await prefs.setString('letter_history', jsonEncode(trimmed));
  }

  // ==================== VOICE RECORDING ====================
  Future<void> _toggleRecord() async {
    if (!_isRecording) {
      final hasPerm = await _recorder.hasPermission();
      if (!hasPerm) {
        _showSnack('Microphone permission allow kara.');
        return;
      }
      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/patrasetu_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 16000,
        ),
        path: outPath,
      );
      setState(() {
        _isRecording = true;
        _recordSec = 0;
        _audioPath = null;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recordSec++);
      });
    } else {
      _timer?.cancel();
      final path = await _recorder.stop();
      setState(() {
        _isRecording = false;
        _audioPath = path;
      });
      _showSnack('Voice recorded (${_recordSec}s)! Ready for Gemini.');
    }
  }

  // ==================== REF DOCS & CAMERA ====================
  Future<void> _pickFiles() async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'txt'],
    );
    if (res != null) {
      setState(() {
        for (final f in res.files) {
          if (f.path != null && !_refPaths.contains(f.path)) {
            _refPaths.add(f.path!);
          }
        }
      });
    }
  }

  Future<void> _scanWithCamera() async {
    final picker = ImagePicker();
    final photo = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (photo != null) {
      setState(() => _refPaths.add(photo.path));
    }
  }

  // ==================== GEMINI CALLS ====================
  LetterDraft _readEditor() => LetterDraft(
        transcript: _lastTranscript,
        jaavakKramank: _jaavakCtrl.text.trim(),
        dinank: _dinankCtrl.text.trim(),
        prati: _pratiCtrl.text.trim(),
        vishay: _vishayCtrl.text.trim(),
        sandarbha: _sandarbhaCtrl.text.trim(),
        mahoday: _mahodayCtrl.text.trim(),
        body: _bodyCtrl.text.trim(),
        aaplaVishwasu: _signCtrl.text.trim(),
        pratilipi: _pratilipiCtrl.text.trim(),
      );

  void _populateEditor(LetterDraft d) {
    _lastTranscript = d.transcript;
    _jaavakCtrl.text = d.jaavakKramank;
    _dinankCtrl.text = d.dinank;
    _pratiCtrl.text = d.prati;
    _vishayCtrl.text = d.vishay;
    _sandarbhaCtrl.text = d.sandarbha;
    _mahodayCtrl.text = d.mahoday;
    _bodyCtrl.text = d.body;
    _signCtrl.text = d.aaplaVishwasu;
    _pratilipiCtrl.text = d.pratilipi;
  }

  Future<void> _runGemini({bool isRefine = false}) async {
    if (_isRecording) await _toggleRecord();
    if (_apiKey.trim().isEmpty) {
      _showSnack('Pahilyaanda Settings madhe Gemini API Key taka.');
      setState(() => _tabIndex = 3);
      return;
    }
    if (!isRefine &&
        _audioPath == null &&
        _notesCtrl.text.trim().isEmpty &&
        _refPaths.isEmpty) {
      _showSnack('Voice record kara, notes type kara, kivva ref doc attach kara.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      final draft = await GeminiService.generateLetter(
        apiKey: _apiKey,
        model: _model,
        letterhead: _letterhead,
        letterType: _letterType,
        language: _language,
        tone: _tone,
        typedNotes: _notesCtrl.text.trim(),
        audioPath: isRefine ? null : _audioPath,
        refFilePaths: isRefine ? [] : _refPaths,
        existingLetter: isRefine ? _readEditor() : null,
        refinementInstruction: isRefine ? _refineCtrl.text.trim() : null,
      );

      setState(() {
        _populateEditor(draft);
        _history.insert(0, draft);
        if (isRefine) _refineCtrl.clear();
        _tabIndex = 1; // Switch directly to In-App Letter Editor!
      });
      await _saveHistory();
      _showSnack('Official letter app madhe tayar zale!');
    } catch (e) {
      _showSnack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ==================== EXPORT & SHARE ====================
  Future<void> _exportAndShareDocx() async {
    final draft = _readEditor();
    if (draft.body.isEmpty && draft.vishay.isEmpty) {
      _showSnack('Pahilyaanda letter tayar kara.');
      return;
    }
    try {
      final path = await DocxGenerator.generateDocxFile(draft, _letterhead);
      await Share.shareXFiles(
        [XFile(path)],
        subject: draft.vishay,
        text: 'Official Letter (.docx) generated via PatraSetu AI',
      );
    } catch (e) {
      _showSnack('DOCX Error: $e');
    }
  }

  Future<void> _printOrPdf() async {
    final draft = _readEditor();
    if (draft.body.isEmpty && draft.vishay.isEmpty) {
      _showSnack('Pahilyaanda letter tayar kara.');
      return;
    }
    try {
      await HtmlPrinter.printOrSavePdf(draft, _letterhead);
    } catch (e) {
      _showSnack('Print/PDF Error: $e');
    }
  }

  void _copyLetterText() {
    final l = _readEditor();
    final full = [
      _letterhead.department,
      _letterhead.officeName,
      '${l.jaavakKramank}  |  ${l.dinank}',
      l.prati,
      if (l.vishay.isNotEmpty) 'विषय: ${l.vishay}',
      if (l.sandarbha.isNotEmpty) 'संदर्भ: ${l.sandarbha}',
      l.mahoday,
      l.body,
      l.aaplaVishwasu,
      l.pratilipi,
    ].where((s) => s.trim().isNotEmpty).join('\n\n');

    Clipboard.setData(ClipboardData(text: full));
    _showSnack('Complete letter copy zale!');
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ==================== BUILD UI ====================
  @override
  Widget build(BuildContext context) {
    final screens = [
      _buildComposeTab(),
      _buildEditorTab(),
      _buildHistoryTab(),
      _buildSettingsTab(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('PatraSetu AI',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        actions: [
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.amber),
              ),
            ),
        ],
      ),
      body: screens[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.mic_none),
              selectedIcon: Icon(Icons.mic),
              label: 'Voice & Docs'),
          NavigationDestination(
              icon: Icon(Icons.edit_document),
              selectedIcon: Icon(Icons.description),
              label: 'Letter Editor'),
          NavigationDestination(
              icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(
              icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  // -------------------- TAB 1: VOICE + REF DOCS --------------------
  Widget _buildComposeTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Voice Card
        Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('1. Direct Voice Input (Marathi / English)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _isRecording
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFDC2626),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: _toggleRecord,
                        icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                        label: Text(_isRecording
                            ? 'Stop Recording (${_recordSec}s)'
                            : (_audioPath != null
                                ? 'Re-Record Voice'
                                : 'Tap & Speak Letter')),
                      ),
                    ),
                    if (_audioPath != null && !_isRecording) ...[
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        onPressed: () => setState(() => _audioPath = null),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ]
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _isRecording
                      ? 'Recording chaloo ahe... Bola ani Stop daba.'
                      : (_audioPath != null
                          ? 'Voice audio ready (${_recordSec}s) — Gemini madhe direct process hoil!'
                          : 'Marathi kivva English madhe bola; spelling errors shivay Gemini direct letter draft karel.'),
                  style: TextStyle(
                    fontSize: 12,
                    color: _isRecording
                        ? Colors.red.shade700
                        : (_audioPath != null
                            ? Colors.green.shade700
                            : Colors.blueGrey),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Reference Docs Card
        Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('2. Reference Documents (PDF / Photo / Scan)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickFiles,
                        icon: const Icon(Icons.attach_file),
                        label: const Text('Attach PDF / File'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _scanWithCamera,
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('Scan Photo'),
                      ),
                    ),
                  ],
                ),
                if (_refPaths.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _refPaths
                        .map((p) => Chip(
                              label: Text(
                                p.split(Platform.pathSeparator).last,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onDeleted: () =>
                                  setState(() => _refPaths.remove(p)),
                            ))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Format Options
        Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('3. Format & Additional Notes',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _letterType,
                  decoration: const InputDecoration(
                    labelText: 'Document Type',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    'Shaskiya Patra (Official Letter)',
                    'Tipani / Office Note',
                    'Technical Sanction / Scrutiny Note',
                    'D.O. Letter (Demi-Official)',
                    'Reminder / Smaranpatra',
                    'General Formal Application',
                  ]
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (v) => setState(() => _letterType = v!),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _language,
                        decoration: const InputDecoration(
                          labelText: 'Language',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          'Marathi (Devanagari)',
                          'English',
                          'Marathi + English Summary',
                        ]
                            .map((v) =>
                                DropdownMenuItem(value: v, child: Text(v)))
                            .toList(),
                        onChanged: (v) => setState(() => _language = v!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _tone,
                        decoration: const InputDecoration(
                          labelText: 'Tone',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          'Formal Administrative',
                          'Urgent / Tatkal',
                          'Polite Follow-up',
                          'Strict / Action Required',
                        ]
                            .map((v) =>
                                DropdownMenuItem(value: v, child: Text(v)))
                            .toList(),
                        onChanged: (v) => setState(() => _tone = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Extra Notes / Points (Optional)',
                    hintText: 'Kahi specific mudde, rakkam, kivva nav type kara...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          onPressed: _isLoading ? null : () => _runGemini(isRefine: false),
          icon: const Icon(Icons.auto_awesome),
          label: Text(
            _isLoading
                ? 'Gemini Process Karat Ahe...'
                : 'Generate Official Letter via Gemini',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  // -------------------- TAB 2: IN-APP LETTER EDITOR --------------------
  Widget _buildEditorTab() {
    Widget field(String label, TextEditingController ctrl, {int lines = 1}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: ctrl,
          maxLines: lines,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );
    }

    return Column(
      children: [
        // Export Action Strip
        Container(
          color: const Color(0xFFF1F5F9),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1D4ED8)),
                  onPressed: _exportAndShareDocx,
                  icon: const Icon(Icons.description, size: 18),
                  label: const Text('Word (.docx)'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626)),
                  onPressed: _printOrPdf,
                  icon: const Icon(Icons.picture_as_pdf, size: 18),
                  label: const Text('PDF / Print'),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Copy Full Text',
                onPressed: _copyLetterText,
                icon: const Icon(Icons.copy),
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_lastTranscript.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Text('Voice Transcript: $_lastTranscript',
                      style: const TextStyle(fontSize: 12)),
                ),
              Row(
                children: [
                  Expanded(child: field('Jaavak Kramank', _jaavakCtrl)),
                  const SizedBox(width: 8),
                  SizedBox(width: 125, child: field('Dinank', _dinankCtrl)),
                ],
              ),
              field('Prati / To (Recipient)', _pratiCtrl, lines: 3),
              field('Vishay / Subject', _vishayCtrl, lines: 2),
              field('Sandarbha / References', _sandarbhaCtrl, lines: 2),
              field('Salutation (Mahoday / Sir)', _mahodayCtrl),
              field('Main Letter Body (Majkur)', _bodyCtrl, lines: 10),
              field('Signature Block (Aapla Vishwasu)', _signCtrl, lines: 3),
              field('Copy To (Pratilipi)', _pratilipiCtrl, lines: 3),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _refineCtrl,
                      decoration: const InputDecoration(
                        hintText: 'AI Edit (e.g., 7 divasanchi mudat taka)...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed:
                        _isLoading ? null : () => _runGemini(isRefine: true),
                    child: const Text('Refine'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // -------------------- TAB 3: HISTORY --------------------
  Widget _buildHistoryTab() {
    if (_history.isEmpty) {
      return const Center(child: Text('Ajun ekahi letter tayar jhale nahi.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: _history.length,
      itemBuilder: (ctx, i) {
        final item = _history[i];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(
              item.vishay.isEmpty ? 'Untitled Letter' : item.vishay,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text('${item.savedAt}  •  ${item.jaavakKramank}'),
            onTap: () {
              setState(() {
                _populateEditor(item);
                _tabIndex = 1;
              });
            },
          ),
        );
      },
    );
  }

  // -------------------- TAB 4: SETTINGS & LETTERHEAD --------------------
  Widget _buildSettingsTab() {
    Widget f(String lbl, TextEditingController c,
        {bool obscure = false, int lines = 1}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          obscureText: obscure,
          maxLines: lines,
          decoration: InputDecoration(
            labelText: lbl,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text('Gemini API Configuration',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        f('Gemini API Key (Google AI Studio)', _apiKeyCtrl, obscure: true),
        DropdownButtonFormField<String>(
          value: _model,
          decoration: const InputDecoration(
            labelText: 'Gemini Model',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: const ['gemini-2.5-flash', 'gemini-2.5-pro']
              .map((m) => DropdownMenuItem(value: m, child: Text(m)))
              .toList(),
          onChanged: (v) => setState(() => _model = v!),
        ),
        const SizedBox(height: 18),
        const Text('Office Letterhead Details',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        f('Department Header', _deptCtrl),
        f('Office Name', _officeCtrl),
        f('Address', _addrCtrl),
        f('Email / Phone', _contactCtrl),
        f('Outward Prefix (Jaavak Kramank)', _prefixCtrl),
        f('Signing Officer Name', _officerCtrl),
        f('Officer Designation', _desgCtrl, lines: 2),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          onPressed: _saveSettings,
          icon: const Icon(Icons.save),
          label: const Text('Save Settings & Letterhead'),
        ),
      ],
    );
  }
}
