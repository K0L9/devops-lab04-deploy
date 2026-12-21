# Lab04 – Automatyzacja deploymentu

Aplikacja Flask + PostgreSQL (rozwinięcie aplikacji z Lab1) wdrażana automatycznie przez
**GitHub Actions**: build → testy jednostkowe i integracyjne → wdrożenie na środowisko testowe
(**blue-green** w Dockerze) → wdrożenie do **Kubernetes** (kind, **rolling update**) → powiadomienie.

Autor: Mykola Koval (22887)

## Struktura

| ścieżka | zawartość |
|---|---|
| `app/` | aplikacja Flask: `/`, `/health`, `/version`, `/api/notes`, `/metrics` |
| `tests/unit`, `tests/integration` | pytest – testy bez bazy oraz app ↔ PostgreSQL |
| `Dockerfile` | multi-stage: `prod` (gunicorn) i `test` (pytest) |
| `docker-compose.yml` | app + db + kontener testów (profil `test`) – uruchomienie lokalne i testy integracyjne w CI |
| `deploy/docker-compose.test-env.yml` | środowisko testowe: nginx + app-blue + app-green + db |
| `deploy/nginx/` | reverse proxy; aktywny kolor w wolumenie `/etc/nginx/active` |
| `scripts/deploy-bluegreen.ps1` | wdrożenie blue-green z health-checkiem i automatycznym rollbackiem |
| `scripts/switch-color.ps1` | ręczne przełączenie / rollback blue ↔ green |
| `k8s/` | Namespace, ConfigMap, Deployment (RollingUpdate), Service (NodePort), Postgres, konfiguracja kind |
| `.github/workflows/ci-cd.yml` | pipeline CI/CD |

## Endpointy

`/` (strona z wersją i kolorem), `/health`, `/version` (wersja, kolor, commit, instancja), `/api/notes`, `/metrics`.

## Uruchomienie lokalne

```powershell
copy .env.example .env                       # ustaw hasło w .env
docker compose up -d --build                 # app (http://localhost:5000) + db
docker compose --profile test run --rm tests # testy integracyjne
docker compose down -v
```

## Pipeline (`.github/workflows/ci-cd.yml`)

| job | gdzie | co robi |
|---|---|---|
| `build` | ubuntu-latest | ruff, build obrazów `prod` i `test` (wersja `1.0.<nr przebiegu>`), zapis jako artefakt |
| `unit-tests` | ubuntu-latest | pytest `tests/unit` w obrazie testowym |
| `integration-tests` | ubuntu-latest | `docker compose` app + PostgreSQL + kontener z pytest |
| `deploy-test` | self-hosted (Windows, Docker Desktop) | blue-green na `http://localhost:8084` |
| `deploy-k8s` | self-hosted | kind + `kubectl apply -k k8s/`, rolling update, smoke test, `rollout undo` przy błędzie |
| `notify` | ubuntu-latest | podsumowanie przebiegu + komentarz w issue „Status wdrożeń” (powiadomienie e-mail) |

Wyzwalacze: push do `main` i `develop`, pull request do `main`, uruchomienie ręczne.
Wdrożenia wykonują się tylko dla `main`; `develop` i PR przechodzą wyłącznie build + testy.

### Wymagania środowiska testowego
- self-hosted runner z etykietą `lab04` (Windows, Docker Desktop, PowerShell 7, `kind`, `kubectl`),
- sekret repozytorium `TEST_DB_PASSWORD` (hasło bazy środowiska testowego).

## Blue-green (Docker)

```
klient :8084 ──> nginx ──> app-blue   (wersja N)    aktywny
                      └──> app-green  (wersja N+1)  nowy – najpierw health-check
```
1. nowa wersja startuje w nieaktywnym kolorze,
2. skrypt czeka na `healthy` i sprawdza `/version`,
3. dopiero wtedy `nginx -s reload` przełącza ruch (bez przerwy – połączenia w toku są kończone),
4. gdy health-check się nie powiedzie – nowy kolor jest zatrzymywany, ruch zostaje na starej wersji;
   stara wersja działa dalej, więc rollback to `.\scripts\switch-color.ps1 <kolor>` (sekunda).

## Rolling update (Kubernetes)
`maxSurge: 1`, `maxUnavailable: 0`, `readinessProbe` na `/health` – pody wymieniane po jednym,
stary pod usuwany dopiero, gdy nowy jest gotowy. Rollback: `kubectl -n lab04 rollout undo deployment/app`.
