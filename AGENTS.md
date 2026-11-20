# Haggis — instrukcje dla agenta

## Sposób pracy i oszczędzanie tokenów
- Odpowiadaj po polsku, krótko. Raportuj wynik, wykonane sprawdzenia i blokady.
- Wykonuj zlecone zadanie do końca; nie rozszerzaj zakresu o niezwiązane poprawki.
- Zacznij od tej mapy. Czytaj tylko pliki i fragmenty potrzebne do zadania.
- Szukaj przez `rg`; pomijaj `.git`, `build`, `.dart_tool`, `bin`, `obj`,
  wygenerowane zasoby i logi, chyba że dotyczą diagnozowanego problemu.
- Ograniczaj wyniki narzędzi; zamiast pełnych logów pokazuj istotny błąd i kontekst.
- Łącz niezależne odczyty. Nie odczytuj ponownie niezmienionych danych w tej samej pracy.
- Długie procesy sprawdzaj w odstępach 10–30 sekund zamiast co kilka sekund.
- Uruchamiaj testy dotyczące zmiany. Poszerzaj zakres przy zmianach wspólnej logiki
  lub wykrytym ryzyku. Nie powtarzaj udanych sprawdzeń bez nowego powodu.
- Przy samych zmianach dokumentacji sprawdź treść i `git diff --check`; nie buduj APK.
- Nie uruchamiaj dodatkowych agentów bez wyraźnej prośby użytkownika.
- Nie wyszukuj ponownie stabilnych informacji z tej mapy. Sprawdzaj stan zmienny
  (gałąź, diff, wersja, uprawnienia, wynik polecenia) przed zależnymi operacjami.
- Aktualizuj tę mapę, gdy wykonywana zmiana unieważnia jej informacje; utrzymuj ją krótką.

## Mapa projektu
Ścieżki poniżej są względem katalogu głównego repozytorium.

| Obszar | Lokalizacja |
| --- | --- |
| Aplikacja mobilna Flutter | `haggis-platform/client/Haggis.Flutter.UI/` |
| Start, ustawienia, etykieta wersji | Flutter: `lib/main.dart`, `lib/app/` |
| Ekrany i plansza | Flutter: `lib/pages/`, `lib/pages/game/`, `lib/pages/game/widgets/` |
| Sterowanie i modele widoku | Flutter: `lib/controllers/`, `lib/view_models/` |
| Lokalny silnik i AI | Flutter: `lib/local_game/`, `lib/local_game/ai/` |
| Testy Flutter | Flutter: `test/` (struktura odpowiada obszarom kodu) |
| Adres backendu i zasoby | Flutter: `assets/applicationsettings.json`, `assets/` |
| Backend i rozwiązanie .NET | `haggis-platform/backend/HaggisShareProject.sln` |
| Uruchamiany serwer gry | `haggis-platform/backend/src/Haggis.Infrastructure/` |
| Domena, AI, dodatkowy projekt API | Backend: `src/Haggis.Domain/`, `src/Haggis.AI/`, `src/Serwer.API/` |
| Testy i narzędzia backendu | Backend: `tests/`, `tools/` |
| Osobny klient konsolowy | `haggis-platform/client/Haggis.ConsoleUI/` (`HaggisRuntime.csproj`) |
| Dokumentacja i wdrożenie VPS | `haggis-platform/docs/README.md`, `haggis-platform/docs/setup/manual-deploy.md` |
| VS Code | `.vscode/{launch,tasks}.json` oraz Flutter: `.vscode/` i `Haggis.Flutter.UI.code-workspace` |

## Komendy
Z katalogu Fluttera:
```bash
flutter analyze
flutter test test/sciezka_do_testu.dart
flutter test                     # pełny zestaw, gdy uzasadniony
python3 tool/release_android.py --dry-run
env -u HAGGIS_DRIVE_FOLDER python3 tool/release_android.py
python3 tool/release_android.py --drive gdrive:HaggisRelease
```
Ostatnia komenda buduje i publikuje APK — stosuj ją przy zleceniu publikacji.
Samo żądanie builda oznacza komendę bez wysyłania.

Z katalogu głównego repozytorium:
```bash
dotnet test haggis-platform/backend/tests/Game.Engine.Tests/HaggisTests.csproj
dotnet test haggis-platform/backend/tests/Haggis.Infrastructure.Tests/Haggis.Infrastructure.Tests.csproj
dotnet test haggis-platform/backend/HaggisShareProject.sln
git diff --check
```
Lokalny SDK Flutter: `/home/zimoch/develop/flutter/bin/flutter`; Android SDK:
`/home/zimoch/Android/Sdk`. Preferuj narzędzia z PATH; te ścieżki są wskazówką
dla tego komputera, nie wymaganiem dla innych środowisk.

## Wersjonowanie i publikacja Androida
- Jedynym źródłem wersji jest Flutter `pubspec.yaml`: `version: YYYY.M.D+N`.
- Ekran pokazuje `ui-YYYYMMDD-NNN`; `versionCode` to liczba N.
- APK: `build/releases/haggis-game-YYYYMMDD-NNN.apk` — bez `ui` w nazwie.
- Nie podbijaj wersji automatycznie przy buildzie ani zmianie wyłącznie testów.
- `lib/app/app_build_info.dart` czyta pubspec jako zasób; nie przywracaj
  osobnego licznika ani ręcznego `APP_BUILD_LABEL`.
- Folder publikacji: `gdrive:HaggisRelease`. `gdrive` to lokalne połączenie rclone.
- Do wysłania już zbudowanego pliku użyj `rclone copyto ... --immutable`;
  nie buduj go ponownie bez potrzeby. Nie nadpisuj innego wydania pod tą samą nazwą.
- Po wysyłce sprawdź plik na Drive (np. rozmiar i sumę przez `rclone check`).
- VS Code: „Haggis: Build Android APK” i „Haggis: Deploy Android to Google Drive”
  są w Run and Debug oraz Tasks. Przy zmianach zachowaj oba warianty workspace.
- Aktualny sposób podpisywania sprawdzaj w `android/app/build.gradle.kts`.
  Nie zapisuj kluczy, haseł ani tokenów w repo lub instrukcjach.

## Git i zachowanie pracy użytkownika
- Przed zmianami Git sprawdź bieżącą gałąź i `git status --short`.
- Nie zakładaj, że aktywną gałęzią jest `develop`; użytkownik pracuje też na feature.
- Dla aktualizacji `develop` pobierz `origin/develop` i preferuj fast-forward.
  Nie scalaj do innej gałęzi tylko dlatego, że jest aktualnie otwarta.
- Zachowuj niezatwierdzone zmiany. Nie wykonuj resetu, czyszczenia ani force-push
  bez odpowiedniej zgody. Stasha nie usuwaj automatycznie; raportuj jego utworzenie.
- Commit, merge i push wykonuj w zakresie zlecenia; raportuj gałąź i hash.
- Nie wpisuj tu zmiennego stanu sesji, numerów bieżących commitów ani tymczasowych błędów.
