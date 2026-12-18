import 'dart:convert';

import 'package:http/http.dart' as http;

/// Languages the app can listen to and speak in.
enum AppLang {
  english('English', 'en', 'en-IN'),
  hindi('हिन्दी', 'hi', 'hi-IN');

  const AppLang(this.label, this.code, this.locale);

  final String label;

  /// Language code, also used as the Wikipedia edition (en / hi).
  final String code;

  /// Locale used for both speech recognition and speech output.
  final String locale;
}

/// What the assistant shows and says back.
class Answer {
  const Answer({
    required this.title,
    required this.body,
    this.spoken,
    this.imageUrl,
    this.source,
  });

  final String title;
  final String body;

  /// Shorter text for the voice; falls back to [body].
  final String? spoken;
  final String? imageUrl;
  final String? source;

  String get speech => spoken ?? body;
}

/// Turns a spoken sentence into an [Answer].
///
/// Built-in: time, date, weather (Open-Meteo), greetings.
/// Everything else: a Wikipedia summary. No API keys needed.
class Assistant {
  Assistant({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  static const _headers = {
    'User-Agent': 'VoiceAssistantApp/1.0 (personal Flutter project)',
    'Accept': 'application/json',
  };

  static final _devanagari = RegExp(r'[\u0900-\u097F]');

  static final _weatherRe = RegExp(
    r'\b(weather|temperature|forecast|raining|humidity)\b|मौसम|तापमान|बारिश',
  );
  static final _timeRe = RegExp(
    r'\b(what time|current time|time now|the time|time is it|time it is)\b|समय|टाइम|कितने बजे',
  );
  static final _dateRe = RegExp(
    r"\b(today'?s date|the date|what date|what day|which day|day is it|date today|date is it)\b|तारीख|कौन सा दिन|कौनसा दिन",
  );
  static final _greetRe = RegExp(
    r'^(hi|hello|hey|good (morning|afternoon|evening))\b|^(नमस्ते|नमस्कार|हेलो|हैलो)',
  );

  static final _enPrefix = RegExp(
    r"^(?:(?:hey|ok|okay|please|can you|could you|tell me|do you know|i want to know|i wanna know|give me|show me)\s+)*"
    r"(?:(?:about|who is|who was|who are|who's|what is|what was|what are|what's|whats|where is|where was|when was|when is|define|explain|search for|search|look up|find|information on|information about|info about|meaning of)\s+)*"
    r"(?:(?:the|a|an)\s+)?",
  );
  static final _hiPrefix = RegExp(r'^(?:मुझे|हमें|कृपया)\s+');
  static final _hiSuffix = RegExp(
    r'\s*(?:के बारे में\s*(?:बताओ|बताइए|बताएं|जानकारी दो)?|के बारे में जानकारी|कौन है|कौन थे|कौन थी|कौन हैं|क्या है|क्या होता है|क्या होती है|क्या हैं|बताओ|बताइए|बताएं)\s*[?।.!]*$',
  );

  static const _enDays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
  ];
  static const _enMonths = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December',
  ];
  static const _hiDays = [
    'सोमवार', 'मंगलवार', 'बुधवार', 'गुरुवार', 'शुक्रवार', 'शनिवार', 'रविवार',
  ];
  static const _hiMonths = [
    'जनवरी', 'फ़रवरी', 'मार्च', 'अप्रैल', 'मई', 'जून', 'जुलाई', 'अगस्त',
    'सितंबर', 'अक्टूबर', 'नवंबर', 'दिसंबर',
  ];

  Future<Answer> answer(String raw, AppLang lang) async {
    final original = raw.trim();
    final text = original.toLowerCase();
    try {
      if (_weatherRe.hasMatch(text)) return await _weather(text, lang);
      if (_timeRe.hasMatch(text)) return _time(lang);
      if (_dateRe.hasMatch(text)) return _date(lang);
      final wordCount = text.split(RegExp(r'\s+')).length;
      if (wordCount <= 4 && _greetRe.hasMatch(text)) return _greeting(lang);
      return await _wikipedia(original, lang);
    } catch (_) {
      return _offline(lang);
    }
  }

  // ---------------------------------------------------------------- basics

  Answer _greeting(AppLang lang) {
    if (lang == AppLang.hindi) {
      return const Answer(
        title: 'नमस्ते!',
        body: 'नमस्ते! आप मुझसे समय, मौसम या किसी भी विषय के बारे में पूछ सकते हैं।',
      );
    }
    return const Answer(
      title: 'Hello!',
      body: "Hello! Ask me about the weather, the time, or any topic you're curious about.",
    );
  }

  Answer _time(AppLang lang) {
    final now = DateTime.now();
    final h12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final mm = now.minute.toString().padLeft(2, '0');
    final ampm = now.hour < 12 ? 'AM' : 'PM';
    final shown = '$h12:$mm $ampm';

    if (lang == AppLang.hindi) {
      final period = now.hour < 4
          ? 'रात'
          : now.hour < 12
              ? 'सुबह'
              : now.hour < 16
                  ? 'दोपहर'
                  : now.hour < 20
                      ? 'शाम'
                      : 'रात';
      final spoken = now.minute == 0
          ? 'अभी $period के $h12 बजे हैं।'
          : 'अभी $period के $h12 बजकर ${now.minute} मिनट हुए हैं।';
      return Answer(title: 'समय', body: 'अभी समय $shown है।', spoken: spoken);
    }
    return Answer(title: 'Time', body: 'It is $shown.');
  }

  Answer _date(AppLang lang) {
    final n = DateTime.now();
    if (lang == AppLang.hindi) {
      return Answer(
        title: 'तारीख',
        body: 'आज ${_hiDays[n.weekday - 1]}, ${n.day} ${_hiMonths[n.month - 1]} ${n.year} है।',
      );
    }
    return Answer(
      title: 'Date',
      body: 'Today is ${_enDays[n.weekday - 1]}, ${n.day} ${_enMonths[n.month - 1]} ${n.year}.',
    );
  }

  // --------------------------------------------------------------- weather

  Future<Answer> _weather(String lower, AppLang lang) async {
    final isHi = lang == AppLang.hindi;
    final cityQuery = _extractCity(lower);

    double lat;
    double lon;
    String place;

    if (cityQuery != null) {
      final geo = await _getJson(Uri.https(
        'geocoding-api.open-meteo.com',
        '/v1/search',
        {'name': cityQuery, 'count': '1', 'language': lang.code, 'format': 'json'},
      ));
      final results = geo['results'];
      if (results is! List || results.isEmpty) {
        return Answer(
          title: isHi ? 'जगह नहीं मिली' : 'Place not found',
          body: isHi
              ? 'मुझे "$cityQuery" नाम की जगह नहीं मिली। कृपया शहर का नाम फिर से बताइए।'
              : "I couldn't find a place called \"$cityQuery\". Please say the city name again.",
        );
      }
      final r = results.first as Map<String, dynamic>;
      lat = (r['latitude'] as num).toDouble();
      lon = (r['longitude'] as num).toDouble();
      place = (r['name'] as String?) ?? cityQuery;
    } else {
      final here = await _approximateLocation();
      if (here == null) {
        return Answer(
          title: isHi ? 'कौन सा शहर?' : 'Which city?',
          body: isHi
              ? 'मैं आपकी जगह का पता नहीं लगा पाया। कहिए: "पुणे में मौसम"।'
              : "I couldn't work out where you are. Try saying: \"weather in Pune\".",
        );
      }
      lat = here.lat;
      lon = here.lon;
      place = here.city ?? (isHi ? 'आपके इलाके' : 'your area');
    }

    final w = await _getJson(Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': lat.toStringAsFixed(4),
      'longitude': lon.toStringAsFixed(4),
      'current':
          'temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m',
      'daily': 'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      'timezone': 'auto',
      'forecast_days': '1',
    }));

    int round(dynamic v) => (v as num).round();

    final cur = w['current'] as Map<String, dynamic>;
    final daily = w['daily'] as Map<String, dynamic>;
    final temp = round(cur['temperature_2m']);
    final feels = round(cur['apparent_temperature']);
    final humidity = round(cur['relative_humidity_2m']);
    final wind = round(cur['wind_speed_10m']);
    final cond = _wmo(round(cur['weather_code']), isHi);
    final high = round((daily['temperature_2m_max'] as List).first);
    final low = round((daily['temperature_2m_min'] as List).first);
    final popRaw = daily['precipitation_probability_max'];
    final pop = (popRaw is List && popRaw.isNotEmpty && popRaw.first is num)
        ? (popRaw.first as num).round()
        : null;

    if (isHi) {
      final body = '$place: $temp°C, $cond। महसूस हो रहा है $feels°C, नमी $humidity%, '
          'हवा $wind किमी/घंटा। आज का तापमान $low°C से $high°C'
          '${pop != null ? ', बारिश की संभावना $pop%' : ''}।';
      final spoken = '$place में अभी तापमान $temp डिग्री सेल्सियस है और मौसम $cond है। '
          'आज अधिकतम तापमान $high और न्यूनतम $low डिग्री रहेगा'
          '${pop != null ? ', बारिश की संभावना $pop प्रतिशत है' : ''}।';
      return Answer(title: 'मौसम · $place', body: body, spoken: spoken);
    }

    final body = '$place: $temp°C, $cond. Feels like $feels°C, humidity $humidity%, '
        'wind $wind km/h. Today ranges from $low°C to $high°C'
        '${pop != null ? ', with a $pop% chance of rain' : ''}.';
    final spoken = "In $place it's $temp degrees Celsius with $cond. "
        "Today's high is $high and the low is $low degrees"
        '${pop != null ? ', and the chance of rain is $pop percent' : ''}.';
    return Answer(title: 'Weather · $place', body: body, spoken: spoken);
  }

  String? _extractCity(String lower) {
    String? city;
    if (_devanagari.hasMatch(lower)) {
      final m = RegExp(
        r'(.+?)\s*(?:का|की|में|मे)\s*(?:आज\s*का\s*|अभी\s*का\s*)?(?:मौसम|तापमान|बारिश)',
      ).firstMatch(lower);
      city = m?.group(1)?.trim();
      const skip = {'आज', 'अभी', 'यहाँ', 'यहां', 'कल', 'आज का', 'यहाँ का'};
      if (city != null && skip.contains(city)) city = null;
    } else {
      final m = RegExp(
        r"\b(?:in|at|for|of)\s+([a-z][a-z .'-]*?)(?:\s+(?:today|now|tomorrow|currently|please|right now))*\s*[?.!]*$",
      ).firstMatch(lower);
      city = m?.group(1)?.trim();
      if (city != null &&
          RegExp(r'^(the|my|this|your|a|an|our|here|there)\b').hasMatch(city)) {
        city = null;
      }
    }
    if (city == null || city.isEmpty) return null;
    return city;
  }

  /// Rough location from the IP address, used when no city is spoken.
  Future<({double lat, double lon, String? city})?> _approximateLocation() async {
    try {
      final j = await _getJson(Uri.https('ipapi.co', '/json/'));
      final lat = j['latitude'];
      final lon = j['longitude'];
      if (lat is num && lon is num) {
        return (lat: lat.toDouble(), lon: lon.toDouble(), city: j['city'] as String?);
      }
    } catch (_) {
      // fall through
    }
    return null;
  }

  String _wmo(int c, bool isHi) {
    if (c == 0) return isHi ? 'साफ़ आसमान' : 'clear sky';
    if (c == 1 || c == 2) return isHi ? 'आंशिक रूप से बादल' : 'partly cloudy';
    if (c == 3) return isHi ? 'घने बादल' : 'overcast';
    if (c == 45 || c == 48) return isHi ? 'कोहरा' : 'foggy';
    if (c >= 51 && c <= 57) return isHi ? 'हल्की बूंदाबांदी' : 'drizzle';
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return isHi ? 'बारिश' : 'rain';
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return isHi ? 'बर्फबारी' : 'snow';
    if (c >= 95) return isHi ? 'आंधी-तूफ़ान' : 'a thunderstorm';
    return isHi ? 'बदलता मौसम' : 'changing conditions';
  }

  // ------------------------------------------------------------- wikipedia

  Future<Answer> _wikipedia(String original, AppLang lang) async {
    final isHi = lang == AppLang.hindi;
    final topic = _cleanTopic(original);
    if (topic.isEmpty) return _notUnderstood(lang);

    final host = '${lang.code}.wikipedia.org';
    final search = await _getJson(Uri.https(host, '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': topic,
      'srlimit': '3',
      'format': 'json',
      'utf8': '1',
    }));
    final hits = ((search['query'] as Map<String, dynamic>?)?['search'] as List?) ?? const [];

    for (final hit in hits) {
      final title = (hit as Map<String, dynamic>)['title'] as String;
      Map<String, dynamic>? s;
      try {
        final slug = Uri.encodeComponent(title.replaceAll(' ', '_'));
        s = await _getJson(Uri.parse('https://$host/api/rest_v1/page/summary/$slug'));
      } catch (_) {
        s = null;
      }
      if (s == null) continue;

      final extract = (s['extract'] as String?)?.trim() ?? '';
      if (extract.isEmpty || s['type'] == 'disambiguation') continue;

      final thumb = (s['thumbnail'] as Map<String, dynamic>?)?['source'] as String?;
      return Answer(
        title: (s['title'] as String?) ?? title,
        body: extract,
        spoken: _speechSummary(extract),
        imageUrl: thumb,
        source: isHi ? 'विकिपीडिया' : 'Wikipedia',
      );
    }

    return Answer(
      title: isHi ? 'जानकारी नहीं मिली' : 'Nothing found',
      body: isHi
          ? 'मुझे "$topic" के बारे में जानकारी नहीं मिली। कृपया किसी और तरह से पूछिए।'
          : 'I could not find anything about "$topic". Try asking another way.',
    );
  }

  String _cleanTopic(String original) {
    var t = original.trim();
    if (_devanagari.hasMatch(t)) {
      t = t.replaceFirst(_hiPrefix, '');
      for (var i = 0; i < 2; i++) {
        t = t.replaceFirst(_hiSuffix, '');
      }
    } else {
      t = t.toLowerCase().replaceFirst(_enPrefix, '');
    }
    return t.replaceAll(RegExp(r'[?.!।]+$'), '').trim();
  }

  /// First sentence or two, without bracketed pronunciations, for the voice.
  String _speechSummary(String text) {
    final cleaned = text
        .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final sentences = cleaned.split(RegExp(r'(?<=[.!?।])\s+'));
    final out = StringBuffer();
    for (final s in sentences) {
      if (out.isNotEmpty && out.length + s.length > 360) break;
      if (out.isNotEmpty) out.write(' ');
      out.write(s);
      if (out.length >= 220) break;
    }
    final result = out.toString();
    return result.length > 500 ? result.substring(0, 500) : result;
  }

  // --------------------------------------------------------------- helpers

  Answer _notUnderstood(AppLang lang) => lang == AppLang.hindi
      ? const Answer(
          title: 'समझ नहीं आया',
          body: 'मैं समझ नहीं पाया। कृपया फिर से बोलिए।',
        )
      : const Answer(
          title: "Didn't catch that",
          body: "Sorry, I didn't understand. Please try again.",
        );

  Answer _offline(AppLang lang) => lang == AppLang.hindi
      ? const Answer(
          title: 'इंटरनेट की समस्या',
          body: 'मैं इंटरनेट से जानकारी नहीं ला पाया। कृपया कनेक्शन जाँचकर फिर कोशिश कीजिए।',
        )
      : const Answer(
          title: 'Connection problem',
          body: "I couldn't reach the internet. Please check your connection and try again.",
        );

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final res = await _http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode} for $uri');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected response from $uri');
    }
    return decoded;
  }
}
