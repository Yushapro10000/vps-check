#!/usr/bin/env bash
# Локальные проверки без сети, установки пакетов и прав root.
set -eu
script=$(cd "$(dirname "$0")/.." && pwd)/vps-check.sh
bash -n "$script"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir bin
export PATH="$PWD/bin:$PATH"

cat > bin/openssl <<'EOF'
#!/usr/bin/env bash
case "$1" in
  s_client)
    if [[ "$SCENARIO" == old && "$*" == *-verify_* ]]; then
      echo "unknown option"
      exit 1
    fi
    echo '-----BEGIN CERTIFICATE-----'
    echo 'fixture'
    echo '-----END CERTIFICATE-----'
    case "$SCENARIO" in
      mismatch) echo 'Verify return code: 62 (hostname mismatch)' ;;
      missing) ;;
      *) echo 'Verify return code: 0 (ok)' ;;
    esac
    ;;
  x509)
    if [[ "$*" == *-enddate* ]]; then echo "notAfter=Jan 1 00:00:00 2035 GMT"; fi
    if [[ "$SCENARIO" == expired && "$*" == *-checkend* ]]; then exit 1; fi
    ;;
esac
EOF
cat > bin/globalping <<'EOF'
#!/usr/bin/env bash
echo "mock $1"
if [[ "$1" == ping ]]; then exit 7; fi
EOF
printf '%s\n' '#!/usr/bin/env bash' 'echo 192.0.2.1' > bin/curl
printf '%s\n' '#!/usr/bin/env bash' 'echo 192.0.2.1' > bin/getent
printf '%s\n' '#!/usr/bin/env bash' 'exit 1' > bin/nmap
chmod +x bin/*
for cmd in openssl globalping curl getent nmap; do
  [[ "$(command -v "$cmd")" == "$PWD/bin/$cmd" ]] || exit 1
done

check() {
  local expected="$1" rc=0
  shift
  bash "$script" -y "$@" </dev/null >log 2>&1 || rc=$?
  if [[ "$expected" != "$rc" ]]; then
    cat log >&2
    echo "Ожидался код $expected, получен $rc для $*" >&2
    exit 1
  fi
}

check 1 -o result -m ./result 17
[[ ! -e result ]]
check 0 -o result.txt -m result.md 011,17,tspu,тспу
grep -q 'Пропущен:' result.txt
[[ $(grep -c '^| 17 |' result.md) == 1 ]]
check 1 -o missing/file 17
check 1 18
check 1 9,12
grep -q 'mock mtr' log
grep -q 'с ошибкой: 2' log

# Globalping возвращает ошибку, а заглушка curl оставляет пустые файлы.
# Проверяем состав группы по отчёту, без запуска загруженных скриптов.
for selection in ru ip рф,сервисы,services,ru,17; do
  check 1 -m group.md "$selection"
  [[ $(awk -F'|' '/^\| [0-9]+ \|/ {print $2 + 0}' group.md | paste -sd, -) == 12,13,14,15,16,17 ]]
  if grep -q '^>>>>>>>>>> ' log; then exit 1; fi
done
check 0 -m mixed.md 11,17
grep -q '^## Доступность из России (пункты 12–17)' mixed.md

export SCENARIO=ok
check 0 11 https://example.test:8443/path
grep -q 'example.test:8443' log
grep -q 'сертификате: OK' log
for SCENARIO in mismatch missing old expired; do
  check 1 11 example.test
  if grep -q 'сертификате: OK' log; then exit 1; fi
done
echo 'smoke: OK'
