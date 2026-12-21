# Ściąga – Lab4: Automatyzacja deploymentu

Repo: https://github.com/K0L9/devops-lab04-deploy · Sprawozdanie: `Sprawozdania\DEVOPS_Lab4_Koval_Mykola_22887.pdf`

## Co zrobiliśmy (w 30 sekund)
- Aplikacja Flask + PostgreSQL z Lab1, rozszerzona o `/version` (wersja, kolor, commit, nazwa kontenera/poda) i kolorową stronę `/`.
- **Pipeline GitHub Actions** (`.github/workflows/ci-cd.yml`):
  `build` (ruff + obrazy prod/test → artefakt) → `unit-tests` ‖ `integration-tests` → `deploy-test` (blue-green, Docker)
  → `deploy-k8s` (rolling update, kind) → `notify` (komentarz w issue „Status wdrożeń” = powiadomienie + e-mail).
- Wersja obrazu = `1.0.<numer przebiegu>`, commit wbudowany w obraz (`GIT_SHA`).
- Deploy na **self-hosted runnerze** na moim komputerze (etykieta `lab04`), tylko dla `main`. `develop` i PR = tylko CI.
- **Blue-green**: nginx :8084 → `app-blue` / `app-green`. Nowa wersja w nieaktywnym kolorze → health-check → przełączenie nginx (`reload`).
  Przy błędzie nie przełącza (automatyczny rollback). Stary kolor dalej działa → rollback w sekundę.
- **Rolling update** w Kubernetes (kind, NodePort :8085): 3 repliki, `maxSurge: 1`, `maxUnavailable: 0`, `readinessProbe` /health.
- Pomiar: 2428 żądań w trakcie wdrożenia, 0 błędów na obu środowiskach. Blue-green przełącza się atomowo, a rolling przez ~8 s miesza wersje.
- Test zepsutej wersji (`1.0.99-bad`, port 5001): blue-green nie przełączył ruchu, w k8s stare pody działały dalej → `rollout undo`.

## Dlaczego tak
- **Artefakt z obrazem** („build once, deploy many”): testujemy i wdrażamy dokładnie ten sam obraz.
- **Self-hosted runner**: GitHub nie ma dostępu do mojego komputera, więc runner sam pobiera zadania z GitHuba (połączenie wychodzące, bez otwierania portów).
- **Sekret `TEST_DB_PASSWORD`** w GitHub Secrets → zmienna środowiskowa / Secret w k8s. Nigdy w kodzie.
- **Publiczne repo + self-hosted runner** = ryzyko (obcy PR mógłby uruchomić kod na moim komputerze), dlatego PR z forków wymagają zatwierdzenia, a deploy nie działa dla `pull_request`.
- **kind** zamiast Kubernetesa w Docker Desktop: klaster tworzy sam pipeline, nie trzeba ruszać ustawień Dockera.

## Najważniejsze komendy
```powershell
# lokalnie (pkt 2)
docker compose up -d --build ; docker compose --profile test run --rm tests
# runner
gh api -X POST repos/K0L9/devops-lab04-deploy/actions/runners/registration-token
.\config.cmd --url https://github.com/K0L9/devops-lab04-deploy --token <T> --labels lab04 ; .\run.cmd
gh secret set TEST_DB_PASSWORD -R K0L9/devops-lab04-deploy
# pipeline
gh workflow run ci-cd.yml --ref main ; gh run watch <id> ; gh run rerun <id> --failed
# blue-green
.\scripts\deploy-bluegreen.ps1 -Tag 1.0.9 ; .\scripts\switch-color.ps1 blue
# kubernetes
kind create cluster --config k8s/kind-config.yaml ; kind load docker-image lab04-app:1.0.9 --name lab04
kubectl --context kind-lab04 apply -k k8s/
kubectl -n lab04 rollout status deployment/app ; kubectl -n lab04 rollout undo deployment/app
kubectl -n lab04 rollout history deployment/app
```

## Pytania, które może zadać prowadzący
1. **Czym różni się blue-green od rolling update?**
   Blue-green: dwie pełne kopie, ruch przełączany naraz, natychmiastowy rollback, ale podwójne zasoby.
   Rolling: pody wymieniane stopniowo (tylko +1 pod), taniej, ale przez chwilę działają dwie wersje naraz,
   a rollback to ponowna wymiana podów. W naszym pomiarze obie dały 0 błędów.
2. **Co się stanie, gdy nowa wersja jest zepsuta?**
   Blue-green: skrypt czeka na `healthy` i sprawdza `/version`. Jeśli się nie uda, zatrzymuje nowy kolor, a nginx nadal wskazuje stary.
   K8s: nowy pod nie przechodzi `readinessProbe`, więc nie dostaje ruchu. `maxUnavailable: 0` → stare pody zostają.
   Pipeline wykonuje `kubectl rollout undo` (`if: failure()`).
3. **Po co self-hosted runner i jak działa?**
   Środowisko testowe jest na moim komputerze. Runner (program w `actions-runner`) łączy się z GitHubem, pobiera joby
   z pasującymi etykietami (`[self-hosted, windows, lab04]`) i wykonuje je lokalnie z dostępem do Dockera.
4. **Jak testy integracyjne różnią się od jednostkowych?**
   Jednostkowe: logika endpointów bez bazy (monkeypatch), szybkie. Integracyjne: `docker compose` z prawdziwym PostgreSQL;
   test → HTTP → aplikacja → baza i weryfikacja wprost w bazie. W CI hasło do bazy jest losowe przy każdym przebiegu.
5. **Skąd wiesz, jaka wersja działa na środowisku i skąd pochodzi?**
   `/version` zwraca `version` (= numer przebiegu) i `commit` (SHA z `github.sha` przekazany jako build-arg).
   Do tego GitHub Environments (`test`, `test-k8s`) zapisują historię wdrożeń, a `rollout history` w k8s ma `CHANGE-CAUSE` z numerem pipeline.

## Napotkane problemy (krótko)
- kind/kubelet 1.37 odmawia pracy na cgroup v1 (WSL2 Docker Desktop) → `failCgroupV1: false` w `kind-config.yaml`.
- Wyłączony Docker Desktop → deploy padł → uruchomienie Dockera + `gh run rerun --failed`.
- nginx restartował się przy każdym deployu (nowe ID obrazu) → tag obrazu = hash plików konfiguracji.
- `notify` traktował `cancelled` jako OK → poprawione.
