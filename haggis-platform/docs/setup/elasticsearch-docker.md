# Elasticsearch w Dockerze — komputer lokalny i VPS

Instrukcja ręczna dla Linuxa (Omarchy i Debian 12). Zapisanie tego pliku
nie instaluje żadnych usług. Wszystkie polecenia wykonujesz sam w terminalu.

## Co powstanie

- Jednowęzłowy Elasticsearch z darmową licencją Basic, hasłem i HTTPS.
- Kontener `haggis-elasticsearch` z limitem 2 GB RAM.
- Trwałe wolumeny danych i konfiguracji (w tym certyfikatów).
- Port 9200 dostępny tylko na localhost; dostęp zdalny przez SSH.

To pierwszy etap diagnostyki. Nie instaluje Kibany, nie zbiera automatycznie
logów backendu i nie dodaje wysyłania logów z Androida. Telefon nie powinien
łączyć się bezpośrednio z bazą ani używać konta administratora `elastic`.
Lokalna instalacja i VPS mają oddzielne dane, certyfikaty i hasła.

## 1. Sprawdzenie wymagań — lokalny komputer

```bash
sudo docker version
sudo docker info
free -h
df -h /
sudo docker ps -a --filter name=haggis-elasticsearch
```

Docker musi działać. Zapewnij miejsce na obraz i rosnące dane oraz zapas RAM
poza limitem kontenera. Limit 2 GB jest punktem startowym dla małej instalacji,
nie gwarancją wydajności przy dowolnej liczbie logów.

Jeżeli istnieje już kontener o tej nazwie, nie twórz drugiego i nie usuwaj
wolumenów. Sprawdź jego stan i przejdź do rozdziału „Codzienna obsługa”.

## 2. Ustawienie systemu Linux

Sprawdź:

```bash
sysctl vm.max_map_count
```

Jeżeli wynik jest mniejszy niż `1048576`, ustaw wartość tymczasowo:

```bash
sudo sysctl -w vm.max_map_count=1048576
```

Aby utrzymać ją po restarcie, utwórz dedykowany plik. Jeśli już istnieje,
najpierw sprawdź jego zawartość i nie nadpisuj innych ustawień:

```bash
cat /etc/sysctl.d/99-haggis-elasticsearch.conf 2>/dev/null
```

```bash
echo 'vm.max_map_count=1048576' | sudo tee /etc/sysctl.d/99-haggis-elasticsearch.conf
sudo sysctl -p /etc/sysctl.d/99-haggis-elasticsearch.conf
```

Jeśli obecna wartość jest wyższa, pozostaw ją bez zmian. Jest to ustawienie
hosta, nie kontenera; na VPS wykonuje się je osobno.

## 3. Pierwsze uruchomienie Elasticsearch

Instrukcja przypina wersję `9.5.7` wskazaną w dokumentacji Elastic podczas
jej przygotowania. Przy aktualizacjach świadomie wybieraj konkretny tag;
nie używaj `latest` i nie obniżaj wersji obrazu na istniejących danych.

```bash
sudo docker pull docker.elastic.co/elasticsearch/elasticsearch:9.5.7

sudo docker run -d \
  --name haggis-elasticsearch \
  --restart unless-stopped \
  --memory 2g \
  -p 127.0.0.1:9200:9200 \
  -e discovery.type=single-node \
  -e xpack.license.self_generated.type=basic \
  -v haggis-es-data:/usr/share/elasticsearch/data \
  -v haggis-es-config:/usr/share/elasticsearch/config \
  --log-opt max-size=10m \
  --log-opt max-file=3 \
  docker.elastic.co/elasticsearch/elasticsearch:9.5.7
```

Nie zmieniaj mapowania na `9200:9200`: wystawiłoby port na wszystkich
interfejsach. Nie wyłączaj `xpack.security` ani weryfikacji certyfikatów.

Sprawdź start:

```bash
sudo docker logs -f --tail=100 haggis-elasticsearch
```

Poczekaj na uruchomienie węzła. `Ctrl+C` kończy tylko podgląd.
Automatyczna konfiguracja bezpieczeństwa podczas pierwszego startu tworzy
certyfikaty. Polecenie z `-d` nie wymaga przechwytywania początkowego hasła:
w następnym kroku ustawisz własne.

## 4. Hasło administratora i test HTTPS

```bash
sudo docker exec -it haggis-elasticsearch \
  /usr/share/elasticsearch/bin/elasticsearch-reset-password \
  -u elastic -i
```

Ustaw silne hasło i zapisz je w menedżerze haseł. Nie zapisuj go w repozytorium
ani w poleceniach terminala. Konto `elastic` służy do administracji, nie do
codziennego wysyłania logów z aplikacji.

Skopiuj publiczny certyfikat CA:

```bash
mkdir -p ~/haggis-elastic
sudo docker cp \
  haggis-elasticsearch:/usr/share/elasticsearch/config/certs/http_ca.crt \
  ~/haggis-elastic/http_ca.crt
sudo chown "$(id -un):$(id -gn)" ~/haggis-elastic/http_ca.crt
```

```bash
curl --fail --cacert ~/haggis-elastic/http_ca.crt \
  -u elastic https://localhost:9200
```

`curl` zapyta o hasło. Odpowiedź powinna zawierać JSON z `cluster_name`
i `version.number`. Następnie:

```bash
curl --fail --cacert ~/haggis-elastic/http_ca.crt \
  -u elastic 'https://localhost:9200/_cluster/health?pretty'

curl --fail --cacert ~/haggis-elastic/http_ca.crt \
  -u elastic 'https://localhost:9200/_license?pretty'
```

Licencja powinna być typu `basic`. Stan `yellow` na pojedynczym węźle może
wynikać z nieprzydzielonych replik; `red` wymaga diagnozy. Nie oznacza to,
że dowolny stan `yellow` należy ignorować.

## 5. Test zapisu i odczytu

Utwórz wyłącznie testowy indeks z zerową liczbą replik:

```bash
curl --fail --cacert ~/haggis-elastic/http_ca.crt -u elastic \
  -X PUT 'https://localhost:9200/haggis-install-check' \
  -H 'Content-Type: application/json' \
  -d '{"settings":{"number_of_shards":1,"number_of_replicas":0}}'

curl --fail --cacert ~/haggis-elastic/http_ca.crt -u elastic \
  -X PUT 'https://localhost:9200/haggis-install-check/_doc/1?refresh=wait_for' \
  -H 'Content-Type: application/json' \
  -d '{"gameId":"installation-test","commandId":"test-1","event":"installation.checked","source":"manual"}'

curl --fail --cacert ~/haggis-elastic/http_ca.crt -u elastic \
  'https://localhost:9200/haggis-install-check/_doc/1?pretty'
```

Oczekiwane: `found: true` i dokument w `_source`. Jeśli indeks już istnieje,
pomiń jego tworzenie; ponowne zapisanie dokumentu `1` aktualizuje tylko ten
dokument testowy. Po sprawdzeniu możesz usunąć **wyłącznie indeks testowy**:

```bash
curl --fail --cacert ~/haggis-elastic/http_ca.crt -u elastic \
  -X DELETE 'https://localhost:9200/haggis-install-check'
```

## 6. Instalacja na VPS

Z lokalnego terminala:

```bash
ssh haggis
```

Jeśli klucz wymaga odblokowania, na lokalnym komputerze:

```bash
export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent.socket"
ssh-add ~/.ssh/haggis_ed25519
ssh haggis
```

Na VPS sprawdź zasoby i istniejące usługi:

```bash
free -h
df -h /
sudo docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}'
sudo docker stats --no-stream
```

Wykonaj **kroki 1–5 w sesji SSH**, z osobnym hasłem. Utrwal ustawienie
`vm.max_map_count` z kroku 2. Nie zatrzymuj kontenera gry i nie modyfikuj jego
Compose. Te same nazwy kontenera/wolumenów na innym komputerze nie kolidują.

Sprawdź mapowanie portu:

```bash
sudo docker port haggis-elasticsearch
```

Oczekiwane: `9200/tcp -> 127.0.0.1:9200`. Nie otwieraj publicznie portów
9200 ani 9300 w zaporze OVH. Konfiguracja ogranicza ruch do localhost i
prywatnej sieci Dockera, a zdalną administrację zapewnia tunel SSH.

Nie kopiuj lokalnych wolumenów do VPS. W tym kroku powstaje nowa, pusta baza.

## 7. Dostęp do VPS przez tunel SSH

Wyjdź z sesji VPS (`exit`) i na **lokalnym komputerze** wykonaj:

```bash
mkdir -p ~/haggis-elastic
scp haggis:~/haggis-elastic/http_ca.crt ~/haggis-elastic/vps-http_ca.crt
ssh -o ExitOnForwardFailure=yes -N -L 127.0.0.1:19200:127.0.0.1:9200 haggis
```

Ostatnie polecenie pozostaje aktywne bez wyświetlania powłoki — to normalne.
Zostaw terminal otwarty. W drugim lokalnym terminalu:

```bash
curl --fail --cacert ~/haggis-elastic/vps-http_ca.crt \
  -u elastic https://localhost:19200
```

Podaj **hasło Elasticsearch z VPS**, nie hasło lokalnej bazy ani SSH.

- `localhost:9200` — lokalny Elasticsearch.
- `localhost:19200` — Elasticsearch VPS przez tunel.
- `Ctrl+C` w terminalu tunelu zamyka tunel, nie zatrzymuje bazy.

## 8. Codzienna obsługa

Polecenia wykonuj na komputerze, którego Elasticsearch chcesz obsługiwać:

```bash
sudo docker ps -a --filter name=haggis-elasticsearch
sudo docker logs -f --tail=100 haggis-elasticsearch
sudo docker stats --no-stream haggis-elasticsearch
sudo docker stop haggis-elasticsearch
sudo docker start haggis-elasticsearch
sudo docker restart haggis-elasticsearch
```

Wolumeny zachowują dane po restarcie kontenera. Nie są jednak kopią zapasową.
Nie usuwaj `haggis-es-data` ani `haggis-es-config` w ramach normalnej obsługi.
Nie kopiuj na żywo katalogu danych jako backupu — do zabezpieczenia danych
Elasticsearch używa mechanizmu snapshotów.

Przed podłączeniem rzeczywistych logów trzeba skonfigurować retencję,
np. usuwanie po 7 dniach, oraz monitorowanie wolnego dysku. Opcja
`--log-opt max-size` ogranicza logi konsoli kontenera, **nie indeksy bazy**.

## 9. Typowe problemy

| Objaw | Co zrobić |
| --- | --- |
| `Permission denied (publickey,password)` przy SSH | Odblokuj klucz lokalnie przez `ssh-add`; sprawdź `ssh haggis`. |
| Brak uprawnień do Docker socket | Używaj pokazanych poleceń z `sudo`. |
| Nazwa kontenera zajęta | Sprawdź `docker ps -a`; istniejący kontener uruchom przez `docker start`. |
| Port 9200 zajęty | Sprawdź `ss -ltnp`; nie zatrzymuj nieznanej usługi. Możesz zmienić port hosta na `127.0.0.1:19201:9200` i dostosować adresy. |
| `Connection refused` chwilę po starcie | Poczekaj na gotowość i sprawdź `docker logs`. |
| HTTP 401 | Sprawdź hasło; w razie potrzeby wykonaj ponownie reset hasła z kroku 4. |
| Błąd TLS | Użyj CA z właściwego kontenera i nazwy `localhost`; nie obchodź błędu przez `curl -k`. |
| Brak `http_ca.crt` | Sprawdź logi pierwszego startu; konfiguracja automatyczna mogła zostać pominięta przy użyciu istniejących danych/configu. Nie kasuj wolumenów z danymi. |
| Błąd `vm.max_map_count` | Wykonaj krok 2 na hoście tego kontenera. |
| Kontener kończy się z kodem 137 | Sprawdź OOM poleceniem poniżej; sam kod nie dowodzi braku pamięci. |
| Tunel nie startuje | Sprawdź, czy lokalny port 19200 jest wolny i działa `ssh haggis`. |

```bash
sudo docker inspect haggis-elasticsearch \
  --format 'status={{.State.Status}} exit={{.State.ExitCode}} oom={{.State.OOMKilled}} error={{.State.Error}}'
```

## 10. Kolejne etapy

1. Dodać Kibana w tej samej wersji co Elasticsearch, dostępna przez tunel SSH.
2. Utworzyć osobne uprawnienia/API key do zapisu logów; nie używać `elastic` w aplikacji.
3. Ustawić indeksy, retencję i wspólne pola `gameId`, `commandId`, `clientSessionId`, `orderPointer`.
4. Podłączyć logi backendu i zabezpieczony endpoint przyjmowania diagnostyki Fluttera.

Sama instalacja nie realizuje żadnego z tych etapów.

## Źródła

- [Oficjalna instalacja Elasticsearch w Dockerze](https://www.elastic.co/docs/deploy-manage/deploy/self-managed/install-elasticsearch-docker-basic)
- [Wymagania systemowe Dockera dla Elasticsearch](https://www.elastic.co/docs/deploy-manage/deploy/self-managed/install-elasticsearch-docker-prod)
- [Ustawienie vm.max_map_count](https://www.elastic.co/docs/deploy-manage/deploy/self-managed/vm-max-map-count)
- [Darmowy Basic i płatne subskrypcje](https://www.elastic.co/subscriptions)
