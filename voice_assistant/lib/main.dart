import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'assistant.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceApp());
}

class VoiceApp extends StatelessWidget {
  const VoiceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Voice Assistant',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: const VoicePage(),
    );
  }
}

class _Turn {
  const _Turn(this.question, this.answer);
  final String question;
  final Answer answer;
}

class VoicePage extends StatefulWidget {
  const VoicePage({super.key});

  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Talks to MainActivity.kt: the home-screen widget opens the app with a
  /// "listen" request, delivered either at launch or while the app is open.
  static const _launchChannel = MethodChannel('voice_assistant/launch');

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final Assistant _assistant = Assistant();
  late final AnimationController _pulse;
  late Future<void> _ready;

  AppLang _lang = AppLang.english;
  List<LocaleName> _locales = const [];
  bool _sttReady = false;
  bool _listening = false;
  bool _thinking = false;
  bool _speaking = false;
  bool _handled = false;
  String _transcript = '';
  String _status = '';
  Answer? _answer;
  final List<_Turn> _history = [];

  String _tr(String en, String hi) => _lang == AppLang.hindi ? hi : en;

  // ------------------------------------------------------------- lifecycle

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _status = _tr('Tap the mic and ask me anything', 'माइक दबाएँ और कुछ भी पूछें');
    _launchChannel.setMethodCallHandler((call) async {
      if (call.method == 'startListening') {
        unawaited(_startListening());
      }
      return null;
    });
    _ready = _setup();
  }

  Future<void> _setup() async {
    await _setupTts();
    await _setupStt();
    var fromWidget = false;
    try {
      fromWidget =
          await _launchChannel.invokeMethod<bool>('consumeLaunchRequest') ?? false;
    } catch (_) {
      fromWidget = false;
    }
    if (fromWidget) {
      unawaited(_startListening());
    }
  }

  Future<void> _setupTts() async {
    try {
      await _tts.setSpeechRate(0.47);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
      _tts.setStartHandler(() {
        if (mounted) setState(() => _speaking = true);
      });
      _tts.setCompletionHandler(() {
        if (mounted) setState(() => _speaking = false);
      });
      _tts.setCancelHandler(() {
        if (mounted) setState(() => _speaking = false);
      });
      _tts.setErrorHandler((dynamic msg) {
        if (mounted) setState(() => _speaking = false);
      });
    } catch (_) {
      // Speech output is best effort.
    }
  }

  Future<void> _setupStt() async {
    try {
      _sttReady = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
      if (_sttReady) {
        _locales = await _speech.locales();
      }
    } catch (_) {
      _sttReady = false;
    }
    if (!_sttReady && mounted) {
      setState(() {
        _status = _tr(
          'Microphone permission or speech service is missing. '
              'Allow the microphone and make sure Google Speech Services is installed.',
          'माइक की अनुमति या स्पीच सेवा उपलब्ध नहीं है। माइक की अनुमति दें और Google Speech Services इंस्टॉल रखें।',
        );
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _tts.stop();
      if (_listening) {
        _handled = true;
        _speech.cancel();
        _pulse.stop();
        if (mounted) setState(() => _listening = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse.dispose();
    _speech.cancel();
    _tts.stop();
    super.dispose();
  }

  // ------------------------------------------------------------- listening

  String? _pickLocale(AppLang lang) {
    final want = lang.locale.replaceAll('-', '_').toLowerCase();
    String? sameLanguage;
    for (final l in _locales) {
      final id = l.localeId.replaceAll('-', '_').toLowerCase();
      if (id == want) return l.localeId;
      if (sameLanguage == null && id.startsWith('${lang.code}_')) {
        sameLanguage = l.localeId;
      }
    }
    return sameLanguage;
  }

  Future<void> _startListening() async {
    await _ready;
    if (!mounted || _listening || _thinking) return;
    if (!_sttReady) {
      // Try once more: the user may have just granted the permission.
      await _setupStt();
      if (!_sttReady) return;
    }
    await _tts.stop();
    _handled = false;
    setState(() {
      _listening = true;
      _speaking = false;
      _transcript = '';
      _status = _tr('Listening…', 'सुन रहा हूँ…');
    });
    _pulse.repeat(reverse: true);
    try {
      await _speech.listen(
        onResult: _onResult,
        localeId: _pickLocale(_lang),
        listenFor: const Duration(seconds: 25),
        pauseFor: const Duration(seconds: 3),
      );
    } catch (_) {
      _handled = true;
      _pulse.stop();
      if (mounted) {
        setState(() {
          _listening = false;
          _status = _tr('Could not start listening.', 'सुनना शुरू नहीं हो सका।');
        });
      }
    }
  }

  Future<void> _stopListening() async {
    try {
      await _speech.stop();
    } catch (_) {}
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _listening) _finishListening();
    });
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    setState(() => _transcript = r.recognizedWords);
    if (r.finalResult) _finishListening();
  }

  void _onStatus(String status) {
    if (!mounted) return;
    if (status == 'done' || status == 'notListening') {
      // Give a late final result a moment to arrive first.
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        if (mounted && _listening && !_handled) _finishListening();
      });
    }
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted || _handled) return;
    if (e.errorMsg == 'error_permission') {
      _handled = true;
      _pulse.stop();
      setState(() {
        _listening = false;
        _status = _tr(
          'Microphone permission is needed. Enable it in Settings > Apps > Voice Assistant.',
          'माइक की अनुमति चाहिए। सेटिंग्स > ऐप्स > Voice Assistant में अनुमति दें।',
        );
      });
      return;
    }
    if (_listening) _finishListening();
  }

  Future<void> _finishListening() async {
    if (_handled) return;
    _handled = true;
    _pulse.stop();
    try {
      await _speech.stop();
    } catch (_) {}
    if (!mounted) return;
    final heard = _transcript.trim();
    setState(() => _listening = false);

    if (heard.isEmpty) {
      final msg = _tr(
        "I didn't catch that. Please try again.",
        'मैं सुन नहीं पाया। कृपया फिर से बोलिए।',
      );
      setState(() => _status = msg);
      await _speak(msg);
      return;
    }
    await _respond(heard);
  }

  // -------------------------------------------------------------- answering

  Future<void> _respond(String heard) async {
    setState(() {
      _transcript = heard;
      _thinking = true;
      _status = _tr('Looking that up…', 'ढूँढ रहा हूँ…');
    });
    final ans = await _assistant.answer(heard, _lang);
    if (!mounted) return;
    setState(() {
      _thinking = false;
      _answer = ans;
      _status = _tr('Tap the mic to ask again', 'दोबारा पूछने के लिए माइक दबाएँ');
      _history.insert(0, _Turn(heard, ans));
      if (_history.length > 20) _history.removeLast();
    });
    await _speak(ans.speech);
  }

  Future<void> _ask(String question) async {
    if (_thinking) return;
    await _tts.stop();
    _handled = true;
    await _respond(question);
  }

  Future<void> _speak(String text) async {
    try {
      await _tts.setLanguage(_lang.locale);
      await _tts.speak(text);
    } catch (_) {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _stopSpeaking() async {
    await _tts.stop();
    if (mounted) setState(() => _speaking = false);
  }

  void _changeLanguage(AppLang lang) {
    if (lang == _lang) return;
    _tts.stop();
    setState(() {
      _lang = lang;
      _speaking = false;
      _status = _tr('Tap the mic and ask me anything', 'माइक दबाएँ और कुछ भी पूछें');
    });
  }

  // --------------------------------------------------------------------- UI

  BoxDecoration _cardDecoration() => BoxDecoration(
        color: Colors.white.withAlpha(14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withAlpha(28)),
      );

  List<String> get _suggestions => _lang == AppLang.hindi
      ? const [
          'आज का मौसम कैसा है',
          'अभी क्या समय हुआ है',
          'महात्मा गांधी कौन थे',
          'ब्लैक होल के बारे में बताओ',
        ]
      : const [
          "What's the weather?",
          'What time is it?',
          'Who is Albert Einstein?',
          'Tell me about black holes',
        ];

  @override
  Widget build(BuildContext context) {
    final answer = _answer;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F172A), Color(0xFF1E1B4B)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  children: [
                    if (_transcript.isNotEmpty) _buildTranscript(),
                    if (_thinking)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (answer != null) _buildAnswerCard(answer),
                    if (answer == null && !_listening) ..._buildIntro(),
                    if (_history.length > 1) ..._buildHistory(),
                  ],
                ),
              ),
              _buildMicDock(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.graphic_eq_rounded, color: Color(0xFFA5B4FC)),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Voice Assistant',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              for (final l in AppLang.values)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    label: Text(l.label),
                    selected: _lang == l,
                    onSelected: (_) => _changeLanguage(l),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(_status, style: const TextStyle(color: Colors.white70, fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildTranscript() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _tr('You said', 'आपने कहा'),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            '“$_transcript”',
            style: const TextStyle(fontSize: 20, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  Widget _buildAnswerCard(Answer a) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (a.imageUrl != null)
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      a.imageUrl!,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const SizedBox(width: 72, height: 72),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  a.title,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(a.body, style: const TextStyle(fontSize: 15.5, height: 1.45)),
          const SizedBox(height: 10),
          Row(
            children: [
              if (a.source != null)
                Expanded(
                  child: Text(
                    '${_tr('Source', 'स्रोत')}: ${a.source}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                )
              else
                const Spacer(),
              if (_speaking)
                TextButton.icon(
                  onPressed: _stopSpeaking,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text(_tr('Stop', 'रोकें')),
                )
              else
                TextButton.icon(
                  onPressed: () => _speak(a.speech),
                  icon: const Icon(Icons.volume_up_rounded),
                  label: Text(_tr('Replay', 'फिर सुनें')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildIntro() {
    return [
      const SizedBox(height: 8),
      Text(
        _tr('Try asking', 'ऐसे पूछें'),
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in _suggestions)
            ActionChip(label: Text(s), onPressed: () => _ask(s)),
        ],
      ),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: _cardDecoration(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.widgets_outlined, size: 20, color: Color(0xFFA5B4FC)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _tr(
                  'Tip: long-press your home screen, open Widgets, add "Voice Assistant", '
                      'then tap the widget any time to start talking.',
                  'सुझाव: होम स्क्रीन पर देर तक दबाएँ, विजेट खोलें, "Voice Assistant" जोड़ें, '
                      'फिर कभी भी विजेट दबाकर बोलना शुरू करें।',
                ),
                style: const TextStyle(color: Colors.white70, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildHistory() {
    return [
      const SizedBox(height: 24),
      Text(
        _tr('Earlier', 'पिछले सवाल'),
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      const SizedBox(height: 4),
      for (final t in _history.skip(1))
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            _answer = t.answer;
            _transcript = t.question;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              children: [
                const Icon(Icons.history_rounded, size: 18, color: Colors.white54),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t.question,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _buildMicDock() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20, top: 6),
      child: GestureDetector(
        onTap: _thinking ? null : (_listening ? _stopListening : _startListening),
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) {
            final ring = _listening ? 14.0 + 22.0 * _pulse.value : 0.0;
            return Container(
              width: 96 + ring,
              height: 96 + ring,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _listening ? const Color(0x33EF4444) : Colors.transparent,
              ),
              child: child,
            );
          },
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: _listening
                    ? const [Color(0xFFEF4444), Color(0xFFF97316)]
                    : const [Color(0xFF6366F1), Color(0xFF8B5CF6)],
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 8)),
              ],
            ),
            child: Icon(
              _listening ? Icons.stop_rounded : Icons.mic_rounded,
              size: 40,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
