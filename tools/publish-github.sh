#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if ! command -v gh >/dev/null 2>&1; then
  echo 'Нужен GitHub CLI: установите пакет gh.' >&2
  exit 1
fi

if gh auth status >/dev/null 2>&1; then
  :
elif [[ -n "${GITHUB_TOKEN:-}${GH_TOKEN:-}" ]]; then
  token="${GITHUB_TOKEN:-${GH_TOKEN}}"
  printf '%s\n' "$token" | gh auth login --with-token -h github.com
else
  cat >&2 <<'TXT'
Нет авторизации gh.
  Вариант А: в терминале выполните один раз
      gh auth login

  Вариант Б: разово передать токен (fine-grained или classic с правом repo):
      export GITHUB_TOKEN=ghp_...
      ./tools/publish-github.sh

Затем скрипт создаст публичный репозиторий и выполнит push текущей ветки main.
TXT
  exit 1
fi

REPO_NAME="${REPO_NAME:-sharepoint-dl}"

if git remote get-url origin >/dev/null 2>&1; then
  echo "Удаляю существующий remote origin -> $(git remote get-url origin)"
  git remote remove origin
fi

gh repo create "${REPO_NAME}" --public --description "Parallel SharePoint / OneDrive downloader (curl HTTP/1.1 Range)" \
  --source=. --remote=origin --push

echo "Готово: https://github.com/$(gh api user --jq .login)/${REPO_NAME}"
