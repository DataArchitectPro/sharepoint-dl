#!/usr/bin/env bash
# shellcheck shell=bash
# Parallel Range download from SharePoint/OneDrive-style URLs using curl HTTP/1.1.
#
# Installed alongside cookies-export.py; venv lives under ${XDG_DATA_HOME}/sharepoint-dl/venv .

set -euo pipefail

VERSION="1.0.0"

_SH_DL_SELF=$(readlink -f "${BASH_SOURCE[0]}")
_SHAREPOINT_DL_PKGDIR="$(cd "$(dirname "${_SH_DL_SELF}")" && pwd)"
_COOKIES_HELPER="${_SHAREPOINT_DL_PKGDIR}/cookies-export.py"

_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
_SHAREPOINT_DL_STATEDIR="${_DATA_HOME}/sharepoint-dl"
VENV="${_SHAREPOINT_DL_STATEDIR}/venv"

usage() {
  cat <<EOF
sharepoint-dl — параллельная загрузка больших файлов с SharePoint/OneDrive по Range-запросам.

Использование:
  sharepoint-dl [параметры] <cookies|@токен> <URL> <файл> [чанки]
  sharepoint-dl browse-cookies [параметры Python] ...

Первый синтаксис (загрузка):
  cookies     Файл Netscape (curl или wget с --load-cookies) или токен @auto, @firefox, …
  URL         Полный https:// URL (часто …/download.aspx?…)
  файл        Путь сохранения
  чанки       Число параллельных Range-чанков (по умолчанию 8; см. ключ -p)

Параметры:
  -h, --help            Показать эту справку
      --version         Версия
  -p, --parts N        Число параллельных чанков (приоритет над 4-м позиционным аргументом)
      --merge-cookies    При экспорте из браузера: финальная попытка browser_cookie3.load
      --keep-chunks     Не удалять временный каталог с частями после успеха
      --cookie-domain S Подстрока host для отбора cookies (по умолчанию: sharepoint.com)
  -v, --verbose       После загрузки показать размер каждого чанка

Переменные окружения (эквивалент части параметров):
  KEEP_CHUNKS, COOKIE_DOMAIN, COOKIE_MERGE_ALL (=1), VERBOSE

Подкоманда \`browse-cookies\`:
  Вызывает встроенный Python-скрипт экспорта cookies (см. man sharepoint-dl). Пример:
  sharepoint-dl browse-cookies --browser firefox sharepoint.com -o \$HOME/cookies.txt

Токены @… (cookies из профилей на этой машине):
  @browser или @auto  — автопоиск (Chrome, Chromium, Brave, Edge, …, Firefox …)
  @chrome @chromium @brave @edge @firefox @librewolf
  @opera @opera_gx @vivaldi @arc

Требования: curl, awk, bash, python3 для токенов @… (venv и пакет browser-cookie3 создаются один раз автоматически).

Документация: man sharepoint-dl
Отчёты об ошибках: сохраните вывод --version и параметры без секретных cookies.

EOF
}

ensure_cookie_venv() {
  if [[ ! -x "${VENV}/bin/python" ]]; then
    echo "sharepoint-dl: создаю venv с browser-cookie3 в ${VENV}" >&2
    mkdir -p "${_SHAREPOINT_DL_STATEDIR}"
    python3 -m venv "$VENV"
    "${VENV}/bin/pip" install --disable-pip-version-check -q 'browser-cookie3>=0.19'
  fi
}

# Подкоманда: только экспорт cookies
if [[ "${1:-}" == "browse-cookies" ]]; then
  shift
  ensure_cookie_venv
  exec "${VENV}/bin/python" "$_COOKIES_HELPER" "$@"
fi

PARTS_CLI=""
MERGE_CLI=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --version)
      printf '%s\n' "${VERSION}"
      exit 0
      ;;
    -p|--parts)
      [[ $# -ge 2 ]] || { echo "sharepoint-dl: --parts нужен аргумент N" >&2; exit 2; }
      PARTS_CLI="$2"
      shift 2
      ;;
    --merge-cookies)
      MERGE_CLI=1
      shift
      ;;
    --keep-chunks)
      export KEEP_CHUNKS=1
      shift
      ;;
    --cookie-domain)
      [[ $# -ge 2 ]] || { echo "sharepoint-dl: --cookie-domain нужен строковый фильтр" >&2; exit 2; }
      export COOKIE_DOMAIN="$2"
      shift 2
      ;;
    -v|--verbose)
      export VERBOSE=1
      shift
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "sharepoint-dl: неизвестный параметр: $1" >&2
      echo "Запустите «sharepoint-dl --help»." >&2
      exit 2
      ;;
    *)
      break
      ;;
  esac
done

if [[ $# -lt 3 ]]; then
  echo "sharepoint-dl: не хватает аргументов (cookies|@токен, URL, файл)." >&2
  usage >&2
  exit 2
fi

COOKIE_SPEC="$1"
shift
COOKIE=""
COOKIE_TMPFILE=""

merge_args=()
[[ "$MERGE_CLI" == 1 || "${COOKIE_MERGE_ALL:-}" == 1 ]] && merge_args+=(--merge-all)

if [[ "$COOKIE_SPEC" == @* ]]; then
  ensure_cookie_venv
  COOKIE_TMPFILE=$(mktemp "${TMPDIR:-/tmp}/sharepoint-dl-cookies.XXXXXX")
  dom="${COOKIE_DOMAIN:-sharepoint.com}"
  browser=auto
  case "$COOKIE_SPEC" in
    @browser|@auto)     browser=auto ;;
    @chromium)          browser=chromium ;;
    @chrome)             browser=chrome ;;
    @firefox)            browser=firefox ;;
    @librewolf)          browser=librewolf ;;
    @brave)              browser=brave ;;
    @edge)               browser=edge ;;
    @opera)              browser=opera ;;
    @opera_gx)           browser=opera_gx ;;
    @vivaldi)            browser=vivaldi ;;
    @arc)                browser=arc ;;
    *)
      echo "sharepoint-dl: неизвестный токен браузера: ${COOKIE_SPEC}" >&2
      rm -f "$COOKIE_TMPFILE"
      exit 2 ;;
  esac
  if ! "${VENV}/bin/python" "$_COOKIES_HELPER" "${merge_args[@]}" --browser "$browser" "$dom" >"$COOKIE_TMPFILE"; then
    rm -f "$COOKIE_TMPFILE"
    exit 1
  fi
  COOKIE="$COOKIE_TMPFILE"
else
  COOKIE="$COOKIE_SPEC"
fi

URL="$(printf '%s' "${1:?}" | tr -d '\n\r' | tr -d ' ')"
OUT="${2:?}"
shift 2

POS_PART=""
if [[ $# -ge 1 ]]; then
  POS_PART="${1:?}"
fi

if [[ -n "${PARTS_CLI}" ]]; then
  PARTS="${PARTS_CLI}"
elif [[ -n "${POS_PART}" ]]; then
  PARTS="${POS_PART}"
else
  PARTS="8"
fi

if [[ "$URL" != https://* ]]; then
  echo "sharepoint-dl: URL должен быть https:// …" >&2
  exit 2
fi

tmpdir=$(mktemp -d "${PWD}/${OUT%.tar.gz}.chunks.XXXXXX")
cleanup() {
  if [[ -n "${COOKIE_TMPFILE:-}" ]]; then
    rm -f -- "$COOKIE_TMPFILE"
    COOKIE_TMPFILE=""
  fi
  if [[ -n "${KEEP_CHUNKS:-}" ]]; then
    echo "sharepoint-dl: KEEP_CHUNKS — чанки в: ${tmpdir}" >&2
    return
  fi
  rm -rf "${tmpdir:?}"
}
trap cleanup EXIT

# HTTP/1.1 avoids nghttp2 PROTOCOL_ERROR при множестве параллельных HTTP/2-потоков к download.aspx .
SIZE=$(curl -fsS --http1.1 --cookie "$COOKIE" -I "$URL" \
  | awk 'BEGIN{IGNORECASE=1} /^content-length:/{print $2}' | tr -d '\r' | tail -n1)
if [[ -z "${SIZE:-}" || "$SIZE" -lt 1 ]]; then
  echo "sharepoint-dl: нет корректного Content-Length или доступ запрещён (cookies / URL)." >&2
  exit 1
fi

tot_mib_int=$(( SIZE / 1048576 ))
tot_mib_frac=$(( (SIZE % 1048576) * 10 / 1048576 ))

echo "Всего ${SIZE} байт (~${tot_mib_int}.${tot_mib_frac} MiB), ${PARTS} параллельных Range, HTTP/1.1."
echo "Чанки: ${tmpdir}"

read_ts_ns() {
  local s n
  read -r s n < <(date +'%s %N')
  s=$((10#${s:-0}))
  n=$((10#${n:-0}))
  echo "$(( s * 1000000000 + n ))"
}

sum_downloaded_bytes() {
  local d=0 b f
  shopt -s nullglob
  for f in "${tmpdir}/part-"???; do
    [[ -f "$f" ]] || continue
    b=$(stat -c%s "$f" 2>/dev/null || echo 0)
    b=$((10#${b// /}))
    d=$((d + b))
  done
  shopt -u nullglob
  echo "$d"
}

DOWNLOAD_T0_NS=$(read_ts_ns)
export DOWNLOAD_T0_NS

progress_loop() {
  local d pct mib_int mib_frac cur_t elapsed_ns delta prev_t prev_b inst avg age_ns
  prev_t=$DOWNLOAD_T0_NS
  prev_b=0
  while true; do
    sleep 0.35
    d=$(sum_downloaded_bytes)
    (( d > SIZE )) && d=$SIZE
    cur_t=$(read_ts_ns)
    elapsed_ns=$(( cur_t - prev_t ))
    delta=$(( d - prev_b ))
    pct=$(( d * 100 / SIZE ))
    mib_int=$(( d / 1048576 ))
    mib_frac=$(( (d % 1048576) * 10 / 1048576 ))
    if [[ "$elapsed_ns" -ge 100000000 && "$delta" -ge 0 ]]; then
      inst=$(awk -v di="$delta" -v ns="$elapsed_ns" 'BEGIN { printf "%.1f", (di / (ns / 1e9)) / 1048576 }')
    else
      inst="—"
    fi
    age_ns=$(( cur_t - DOWNLOAD_T0_NS ))
    if [[ "$age_ns" -ge 200000000 ]]; then
      avg=$(awk -v di="$d" -v ns="$age_ns" 'BEGIN { printf "%.1f", (di / (ns / 1e9)) / 1048576 }')
    else
      avg="—"
    fi
    printf '\rСкачано: %d.%d / %d.%d MiB (%d%%)   %s MiB/s   ср. %s MiB/s   ' \
      "$mib_int" "$mib_frac" "$tot_mib_int" "$tot_mib_frac" "$pct" "$inst" "$avg"
    prev_t=$cur_t
    prev_b=$d
  done
}

progress_loop &
progress_pid=$!

width=$(( (SIZE + PARTS - 1) / PARTS ))
fail=0
for ((i = 0; i < PARTS; i++)); do
  start=$(( i * width ))
  end=$(( start + width - 1 ))
  (( end >= SIZE )) && end=$(( SIZE - 1 ))
  pf=$(printf '%s/part-%03d' "$tmpdir" "$i")
  expected=$(( end - start + 1 ))
  (
    set +e
    curl -fsS --http1.1 --cookie "$COOKIE" \
      -H "Range: bytes=${start}-${end}" \
      --retry 3 --retry-delay 2 \
      -o "$pf" "$URL" 2>"${pf}.err"
    rc=$?
    set -e
    if [[ $rc -ne 0 ]]; then
      echo "part $((i + 1))/${PARTS}: curl exit ${rc}" >>"${pf}.err"
      exit 1
    fi
    sz=$(wc -c <"$pf")
    sz=$((10#${sz// /}))
    if [[ "$sz" -ne "$expected" ]]; then
      echo "part $((i + 1))/${PARTS}: size ${sz}, expected ${expected}" >>"${pf}.err"
      exit 1
    fi
    exit 0
  ) &
done

for ((i = 0; i < PARTS; i++)); do
  wait -n || fail=1
done

kill "$progress_pid" 2>/dev/null || true
wait "$progress_pid" 2>/dev/null || true

if [[ "$fail" -ne 0 ]]; then
  printf '\n'
  echo "sharepoint-dl: ошибка чанков, сообщения curl:" >&2
  for ef in "${tmpdir}/part-"*.err; do
    [[ -f "$ef" ]] && [[ -s "$ef" ]] && { echo "--- $ef ---"; cat "$ef"; } >&2
  done
  exit 1
fi

final_d=$(sum_downloaded_bytes)
(( final_d > SIZE )) && final_d=$SIZE
f_mib_int=$(( final_d / 1048576 ))
f_mib_frac=$(( (final_d % 1048576) * 10 / 1048576 ))
end_ns=$(read_ts_ns)
elapsed_ns=$(( end_ns - DOWNLOAD_T0_NS ))
[[ "$elapsed_ns" -lt 1 ]] && elapsed_ns=1
avg_final=$(awk -v di="$final_d" -v ns="$elapsed_ns" \
  'BEGIN { printf "%.1f", (di / (ns / 1e9)) / 1048576 }')
dur_s=$(awk -v ns="$elapsed_ns" 'BEGIN { printf "%.1f", ns / 1e9 }')
printf '\rСкачано: %d.%d / %d.%d MiB (100%%)   средняя %s MiB/s   за %ss            \n' \
  "$f_mib_int" "$f_mib_frac" "$tot_mib_int" "$tot_mib_frac" "$avg_final" "$dur_s"

if [[ -n "${VERBOSE:-}" ]]; then
  for ((i = 0; i < PARTS; i++)); do
    pf=$(printf '%s/part-%03d' "$tmpdir" "$i")
    sz=$(wc -c <"$pf")
    sz=$((10#${sz// /}))
    printf '>>> part %d/%d  %s B\n' "$((i + 1))" "$PARTS" "$sz"
  done
fi

rm -f "${OUT}.tmp"
for ((i = 0; i < PARTS; i++)); do
  cat "$(printf '%s/part-%03d' "$tmpdir" "$i")" >>"${OUT}.tmp"
done
got=$(wc -c <"${OUT}.tmp")
got=$((10#${got// /}))
mv -f "${OUT}.tmp" "$OUT"
trap - EXIT
cleanup

echo "Готово: ${got} байт (ожидалось ${SIZE})"
if command -v realpath >/dev/null 2>&1; then
  echo "Файл: $(realpath "$OUT")"
fi
test "$got" -eq "$SIZE"
