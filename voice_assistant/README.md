# Voice Assistant (Flutter, Android)

Tap the home-screen widget → the app opens and starts **listening** (speech-to-text) → it looks the answer up, **shows it on screen and reads it aloud** (text-to-speech).

## What it can answer (no API keys)

| Say | Source |
|---|---|
| "What time is it?" / "What's the date?" | the phone's clock |
| "What's the weather?" / "Weather in Pune" | Open-Meteo (uses your approximate location if you don't name a city) |
| "Who is Albert Einstein?" / "Tell me about black holes" | Wikipedia summary, with picture |
| "Hello" | greeting |

English and हिन्दी are selectable in the app header (speech recognition, voice and Wikipedia edition all switch).

## Get the APK (easiest: GitHub builds it for you)

1. Create a new GitHub repository and push this folder to it (the `main` branch).
2. Open the repo's **Actions** tab → **Build APK** (it runs automatically on push; or press *Run workflow*).
3. When it turns green, open the run and download the artifact **voice-assistant-apk** → unzip → `app-release.apk`.
4. Copy it to your phone and install it (allow "install unknown apps" when asked).

## Or build locally

Requires Flutter (stable) and the Android SDK.

```bash
bash tool/bootstrap.sh          # generates the standard Android Gradle scaffolding
flutter pub get
flutter build apk --release
# -> build/app/outputs/flutter-apk/app-release.apk
```

The release APK is signed with Flutter's debug key, which is fine for installing on your own phone. Use your own keystore before publishing to the Play Store.

## Using it

1. Open the app once and allow the **microphone**.
2. Long-press the home screen → **Widgets** → **Voice Assistant** → drag the 2×2 widget out.
3. Tap the widget any time: the app opens, listens, answers on screen and out loud.

## Notes

- Speech recognition uses the phone's built-in recognizer (Google Speech Services). Phones without Google services may not support it.
- Weather and Wikipedia answers need an internet connection.
- How the widget works: `VoiceWidgetProvider.kt` puts a tap action on the widget that launches `MainActivity` with a `LISTEN` action; `MainActivity.kt` passes that to Flutter over a method channel (`voice_assistant/launch`), and `lib/main.dart` starts listening.

## Files

- `lib/main.dart` – UI, speech-to-text, text-to-speech, widget launch handling
- `lib/assistant.dart` – turns what you said into an answer
- `android/app/src/main/…` – manifest, widget provider, widget layout/resources
- `tool/bootstrap.sh`, `.github/workflows/build-apk.yml` – scaffolding + APK build
