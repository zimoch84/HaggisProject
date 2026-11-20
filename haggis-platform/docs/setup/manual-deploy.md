# Ręczne budowanie i wdrażanie Haggis na VPS

Instrukcja dla lokalnego Linuxa i VPS `debian@57.129.191.222` z Dockerem
i Compose. Alias `ssh haggis` musi wskazywać ten VPS. Polecenia wykonuj
we wskazanym środowisku. Samo zapisanie tej instrukcji niczego nie wdraża.

Serwer gry to `Haggis.Infrastructure` (.NET 10). Przechowuje gry w pamięci:
restart kończy rozgrywki. Nie potrzebuje obecnie SQL Servera.

## 1. Przygotowanie obrazu — komputer lokalny

Przejdź do repozytorium:

```bash
cd /home/zimoch/Projects/dotnet/HaggisProject/haggis-platform
docker info
```

Poniższy wariant tworzy osobne pliki do ręcznego wdrożenia. Nie korzysta
z istniejącego `docker-compose.yml`, który zawiera nieużywaną bazę SQL,
ani z obecnego Dockerfile ze ścieżkami niedopasowanymi do kontekstu.

```bash
cat > deploy/docker/manual.Dockerfile <<'EOF'
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY backend/src/ ./backend/src/
RUN dotnet restore backend/src/Haggis.Infrastructure/Haggis.Infrastructure.csproj
RUN dotnet publish backend/src/Haggis.Infrastructure/Haggis.Infrastructure.csproj -c Release --no-restore -o /publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
COPY --from=build /publish/ ./
ENTRYPOINT ["dotnet", "Haggis.Infrastructure.dll"]
EOF

cat > deploy/docker/manual.Dockerfile.dockerignore <<'EOF'
**
!backend/
!backend/src/
!backend/src/**
**/bin/
**/obj/
**/logs/
**/*.log
EOF

docker build --platform linux/amd64 -f deploy/docker/manual.Dockerfile -t haggis-server:v1 .
```

VPS ma architekturę x86_64, stąd `linux/amd64`. Jeśli lokalny Docker
zgłosi brak uprawnień do gniazda, wykonuj polecenia `docker` przez `sudo`.

## 2. Lokalny test obrazu

```bash
docker run -d --name haggis-smoke -p 127.0.0.1:18080:8080 haggis-server:v1
curl --fail --retry 10 --retry-all-errors --retry-delay 1 http://127.0.0.1:18080/
docker logs --tail=100 haggis-smoke
docker rm -f haggis-smoke
```

Oczekiwana odpowiedź HTTP: `Haggis.Infrastructure is running.`
To test startu procesu; pełny test gry wymaga dołączenia dwóch klientów.

## 3. Zapis i przesłanie obrazu — komputer lokalny

```bash
docker save -o /tmp/haggis-server-v1.tar haggis-server:v1
ssh haggis 'mkdir -p ~/haggis/logs'
scp /tmp/haggis-server-v1.tar haggis:~/haggis/
```

Nie przesyłaj klucza prywatnego SSH ani haseł. Obraz zawiera opublikowany
backend i środowisko .NET; na VPS nie trzeba instalować SDK.

## 4. Uruchomienie — na VPS

Połącz się: `ssh haggis`. Następnie:

```bash
cd ~/haggis
sudo docker load -i haggis-server-v1.tar

cat > compose.yaml <<'EOF'
services:
  api:
    image: haggis-server:v1
    restart: unless-stopped
    ports:
      - "8080:8080"
    environment:
      ASPNETCORE_URLS: "http://+:8080"
      ASPNETCORE_ENVIRONMENT: "Production"
      GameCommandAudit__Path: "/app/logs/game-commands.log"
      GameCommandAudit__ClearOnStartup: "false"
      GameWebSocketAudit__Path: "/app/logs/game-websocket-outbound.log"
      GameWebSocketAudit__ClearOnStartup: "false"
    volumes:
      - ./logs:/app/logs
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"
EOF

sudo docker compose config
sudo docker compose up -d
sudo docker compose ps
curl --fail http://127.0.0.1:8080/
```

Na lokalnym komputerze sprawdź dostęp z internetu:

```bash
curl --fail http://57.129.191.222:8080/
```

Jeśli lokalny test na VPS działa, a zewnętrzny nie: sprawdź zaporę VPS
i reguły sieciowe OVH dla TCP 8080. Nie wyłączaj całej zapory ani dostępu SSH.
To wariant testowy HTTP/WS bez szyfrowania; przed docelowym udostępnieniem
skonfiguruj domenę i reverse proxy z HTTPS/WSS.

## 5. Połączenie klienta Flutter

Obecny kod nie obsługuje jeszcze `--dart-define=SERVER_BASE_URL`.
W `client/Haggis.Flutter.UI/assets/applicationsettings.json` ustaw:

```json
{
  "serverBaseUrl": "http://57.129.191.222:8080",
  "androidServerBaseUrls": ["http://57.129.191.222:8080"]
}
```

Android korzysta z osobnej listy, więc trzeba zmienić oba pola. Aktualny
manifest Androida pozwala na internet i nieszyfrowane połączenia testowe.

Na lokalnym komputerze:

```bash
cd /home/zimoch/Projects/dotnet/HaggisProject/haggis-platform/client/Haggis.Flutter.UI
flutter devices
flutter run -d emulator-5560
```

Identyfikator emulatora sprawdź w `flutter devices`, bo może się zmienić.
Po zmianie pliku ustawień zatrzymaj aplikację i uruchom ją ponownie.
Klient sam buduje adresy `/ws/global/chat` oraz `/ws/games/{gameId}`.
Nie dodawaj tych ścieżek do bazowego adresu w JSON.

Dla lokalnego backendu emulator Androida używa `http://10.0.2.2:6666`;
`localhost` wewnątrz emulatora oznacza emulator, nie komputer hosta.
Do testu multiplayer użyj dwóch różnych nazw graczy, utwórz pokój,
dołącz drugim klientem i sprawdź synchronizację ruchów.

## 6. Logi i obsługa — na VPS

```bash
cd ~/haggis
sudo docker compose logs -f --tail=100 api
```

`Ctrl+C` kończy podgląd, nie zatrzymuje serwera. Tutaj widać logi konsolowe
ASP.NET i błędy procesu. Szczegółowy audyt gry jest zapisywany do plików:

```bash
sudo tail -F logs/game-commands.log logs/game-websocket-outbound.log
```

Pliki powstają przy zapisaniu pierwszego zdarzenia. Są zachowywane po
odtworzeniu kontenera. Rotacja `10m × 3` obejmuje tylko konsolę Dockera;
pliki audytu należy osobno archiwizować i usuwać po zakończeniu testów.
Mogą zawierać szczegółowe stany gry — nie udostępniaj ich publicznie.

Obecne logi heurystyk AI mają osobny mechanizm wyznaczania ścieżek i nie
są objęte powyższym wolumenem. Ich trwałe przechowywanie wymaga zmiany
konfiguracji ścieżki w kodzie backendu.

```bash
sudo docker compose ps           # status
sudo docker stats --no-stream    # CPU i pamięć
sudo docker compose restart api # restart, utrata bieżących gier
sudo docker compose down        # zatrzymanie i usunięcie kontenera
sudo docker compose up -d        # start w tle
```

Możesz zamknąć SSH: kontener nadal działa.

## 7. Aktualizacja i powrót do poprzedniej wersji

Na komputerze zbuduj kolejny obraz z tagiem `haggis-server:v2`, zapisz
przez `docker save` i prześlij przez `scp` analogicznie do kroków 1–3.
Na VPS wczytaj go i zmień tag w Compose:

```bash
cd ~/haggis
sudo docker load -i haggis-server-v2.tar
sed -i 's/image: haggis-server:v1/image: haggis-server:v2/' compose.yaml
sudo docker compose up -d
sudo docker compose logs --tail=100 api
curl --fail http://127.0.0.1:8080/
```

Zachowaj poprzedni obraz. Aby wycofać aktualizację, zmień `v2` na `v1`
w `compose.yaml` i ponownie wykonaj `sudo docker compose up -d`.
Aktualizacja i rollback przerywają bieżące rozgrywki.


## Wydanie 2026-11-20: UI 030 i wersja backendu

Klient `2026.11.20+30` pokazuje `backend-20261120-001` nad
`ui-20261120-030`, używając tego samego stylu etykiety.
Wersja pochodzi z `/ws/version` i z metadanych assembly serwera;
klient odświeża ją co minutę. Brak odpowiedzi nie blokuje gry i wyświetla
`backend-unavailable`. Początkowo widoczny jest `backend-loading`.

Obraz wdrożony na VPS: `haggis-server:v2`. Powyższe przykłady `v1`
opisują pierwsze wdrożenie. Przy następnych aktualizacjach wybieraj nowy tag
oraz aktualizuj `InformationalVersion` w projekcie backendu. Nie nadpisuj
starego obrazu, jeśli ma służyć do rollbacku.

APK jest budowany poleceniem `flutter build apk --release`. Aktualna
konfiguracja Androida podpisuje go kluczem debug (dystrybucja testowa).
