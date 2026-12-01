#!/bin/bash
# ============================================================================
# Демонстрация и тестирование сервера (практическая работа 2, вариант 10).
#
# Запуск из корня проекта:   bash demo/demo.sh
#
# Скрипт сам собирает исходную версию сервера (коммит ecd9a17) и исправленную,
# запускает их по очереди и выполняет все проверки. После каждого шага он
# останавливается: сделайте снимок экрана (Cmd + Shift + 4) и нажмите Enter.
# ============================================================================

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEMO="$ROOT/demo"
ORIG=/tmp/rest-c-orig
B=http://localhost:8080

R() {   # R METHOD PATH [TOKEN] [BODY]
  local m=$1 p=$2 t=$3 d=$4
  local args=(-s -X "$m" "$B$p" -w '\n%{http_code}')
  local shown="curl -X $m $B$p"
  if [ -n "$t" ]; then args+=(-H "Authorization: Bearer $t"); shown+=" -H \"Authorization: Bearer ${t:0:10}...\""; fi
  if [ -n "$d" ]; then args+=(-H "Content-Type: application/json" -d "$d"); shown+=" -d '$d'"; fi
  local out; out=$(curl "${args[@]}")
  local code=${out##*$'\n'}; local body=${out%$'\n'*}
  printf '\033[1;34m$ %s\033[0m\n' "$shown"
  if [ "$code" -lt 300 ]; then printf '\033[1;32mHTTP %s\033[0m\n' "$code"; else printf '\033[1;31mHTTP %s\033[0m\n' "$code"; fi
  if [ -n "$body" ]; then echo "$body" | python3 "$DEMO/pp.py" | head -n "${MAXL:-40}"; else echo "(пустое тело)"; fi
  echo
}
tok() { curl -s -X POST "$B/api/v1.1/auth/login" -H "Content-Type: application/json" \
        -d "{\"username\":\"$1\",\"password\":\"$2\"}" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("token",""))'; }
step()  { clear; printf '\033[1;35m==================== %s ====================\033[0m\n\n' "$1"; }
pause() { echo; read -r -p "→ Сделайте снимок экрана и нажмите Enter… " _; }
SPID=
stop_server() { [ -n "$SPID" ] && { kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null; }; SPID=; }
start_server() {   # $1 = каталог проекта
  stop_server
  cd "$1" || exit 1
  rm -f data/rest.db
  ./build/rest_server > /tmp/rest_server.log 2>&1 &
  SPID=$!
  cd - >/dev/null
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    curl -s $B/health >/dev/null && return; sleep 0.5; done
  echo "Сервер не запустился, см. /tmp/rest_server.log"; cat /tmp/rest_server.log; exit 1
}
trap stop_server EXIT
set_role() { sqlite3 "$1/data/rest.db" "UPDATE users SET role='$3' WHERE username='$2';"; }
C=/api/v1.1/works/calc-individual
build() {   # $1 = каталог проекта, $2 = quiet
  cd "$1" || exit 1
  if command -v cmake >/dev/null 2>&1 && cmake -B build -DCMAKE_BUILD_TYPE=Release >/tmp/cmake.log 2>&1; then
    [ -z "$2" ] && { printf '\033[1;34m$ cmake -B build && cmake --build build\033[0m\n'; tail -3 /tmp/cmake.log; }
    cmake --build build -j4 >/tmp/build.log 2>&1 || { cat /tmp/build.log; exit 1; }
  else   # запасной вариант без CMake (macOS / Linux)
    [ -z "$2" ] && printf '\033[1;34m$ clang++ -std=c++17 -O2 main.cpp -o build/rest_server -lsqlite3 -pthread\033[0m\n'
    mkdir -p build
    ${CXX:-c++} -std=c++17 -O2 main.cpp -o build/rest_server -lsqlite3 -pthread >/tmp/build.log 2>&1 || { cat /tmp/build.log; exit 1; }
  fi
  [ -z "$2" ] && grep -E "Linking|Built target" /tmp/build.log
  cd - >/dev/null
}

# ---------------------------------------------------------------- сборка
step "1. Сборка исправленной версии"
build "$ROOT"
printf '\033[1;34m$ ./build/rest_server\033[0m\n'
start_server "$ROOT"; head -4 /tmp/rest_server.log
pause

echo "Сборка исходной версии (ecd9a17) для сравнения…"
rm -rf "$ORIG"; git -C "$ROOT" worktree prune
git -C "$ROOT" worktree add -f "$ORIG" ecd9a17 >/dev/null 2>&1
cp "$ROOT/CMakeLists.txt" "$ORIG/CMakeLists.txt"     # только правка сборки
build "$ORIG" quiet
start_server "$ORIG"
U=$(tok user1 user1); A=$(tok admin1 admin1)
R POST /api/v1.1/auth/register "" '{"username":"student1","password":"pass1234"}' >/dev/null
S=$(tok student1 pass1234)

# ---------------------------------------------------------------- исходная версия
step "2. ИСХОДНАЯ версия: текст ошибки заменён на «Request failed»"
R POST /api/v1.1/auth/register "" '{"username":"student1","password":"pass1234"}'
R POST /api/v1.1/auth/login "" '{"username":"student1","password":"wrong"}'
pause
step "3. ИСХОДНАЯ версия: ошибки RBAC"
R GET /api/v1.1/auth/users
R PUT /api/v1.1/auth/users/password "$A" '{"username":"owner1","new_password":"owner1"}'
R PUT /api/v1.1/auth/users/password "$A" '{"username":"ghost","new_password":"ghost123"}'
pause
step "4. ИСХОДНАЯ версия: admin1 удаляет администратора admin2 и себя"
R POST /api/v1.1/auth/register "" '{"username":"admin2","password":"admin2"}' >/dev/null
set_role "$ORIG" admin2 admin
R DELETE /api/v1.1/auth/users "$A" '{"username":"admin2"}'
R DELETE /api/v1.1/auth/users "$A" '{"username":"admin1"}'
pause
step "5. ИСХОДНАЯ версия: журнал без даты, демо-модуль, счётчики"
A=$(tok owner1 owner1)
R POST /api/v1.1/works/calc "$S" '{"numbers":[15,25,35,7,7]}'
R POST /api/v1.1/works/calc "$S" '{"numbers":[]}'
R GET /api/v1.1/counters
MAXL=14 R GET /api/v1.1/admin/stats "$A"
pause
step "6. Встроенные автотесты /admin/run-tests"
MAXL=20 R GET /api/v1.1/admin/run-tests "$A"
pause

# ---------------------------------------------------------------- исправленная версия
start_server "$ROOT"
U=$(tok user1 user1); A=$(tok admin1 admin1); O=$(tok owner1 owner1)
R POST /api/v1.1/auth/register "" '{"username":"student1","password":"pass1234"}' >/dev/null
R POST /api/v1.1/auth/register "" '{"username":"admin2","password":"admin2"}' >/dev/null
set_role "$ROOT" admin2 admin
S=$(tok student1 pass1234)

step "7. ИСПРАВЛЕНО: текст ошибок сохраняется, без токена — 401"
R POST /api/v1.1/auth/register "" '{"username":"student1","password":"pass1234"}'
R POST /api/v1.1/auth/login "" '{"username":"student1","password":"wrong"}'
R GET /api/v1.1/auth/users
pause
step "8. ИСПРАВЛЕНО: проверки RBAC"
R GET /api/v1.1/auth/users "$U"
R PUT /api/v1.1/auth/users/password "$A" '{"username":"owner1","new_password":"owner1"}'
R PUT /api/v1.1/auth/users/password "$A" '{"username":"ghost","new_password":"ghost123"}'
R DELETE /api/v1.1/auth/users "$A" '{"username":"admin2"}'
pause
step "9. ИСПРАВЛЕНО: журнал logs с датой"
MAXL=26 R GET /api/v1.1/admin/stats "$A"
pause

# ---------------------------------------------------------------- модуль варианта 10
step "10. Вариант 10: контрольный пример"
R POST $C "$S" '{"present_value":10000,"annual_rate":8,"years":3,"compounding_periods_per_year":12}'
pause
step "11. Вариант 10: ежегодная и ежеквартальная капитализация"
R POST $C "$S" '{"present_value":1000,"annual_rate":10,"years":2,"compounding_periods_per_year":1}'
R POST $C "$S" '{"present_value":50000,"annual_rate":12,"years":5,"compounding_periods_per_year":4}'
pause
step "12. Граничные значения внутри области"
R POST $C "$S" '{"present_value":100,"annual_rate":0.1,"years":1,"compounding_periods_per_year":1}'
R POST $C "$S" '{"present_value":100,"annual_rate":200,"years":50,"compounding_periods_per_year":12}'
pause
step "13. Значения за границами"
R POST $C "$S" '{"present_value":99.99,"annual_rate":8,"years":3,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":10000,"annual_rate":0.09,"years":3,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":10000,"annual_rate":200.01,"years":3,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":10000,"annual_rate":8,"years":0,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":10000,"annual_rate":8,"years":51,"compounding_periods_per_year":12}'
pause
step "14. Невалидные данные (1)"
R POST $C "$S" '{"present_value":10000,"annual_rate":8,"years":3,"compounding_periods_per_year":2}'
R POST $C "$S" '{"present_value":10000,"annual_rate":8,"years":2.5,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":10000,"annual_rate":8,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":"10000","annual_rate":8,"years":3,"compounding_periods_per_year":12}'
pause
step "15. Невалидные данные (2)"
R POST $C "$S" '{"present_value":10000,"annual_rate":null,"years":3,"compounding_periods_per_year":12}'
R POST $C "$S" '[10000,8,3,12]'
R POST $C "$S" ''
R POST $C "$S" '{"present_value":-5000,"annual_rate":8,"years":3,"compounding_periods_per_year":12}'
R POST $C "$S" '{"present_value":5e15,"annual_rate":8,"years":3,"compounding_periods_per_year":12}'
pause
step "16. Авторизация модуля"
R POST $C "" '{"present_value":10000,"annual_rate":8,"years":3,"compounding_periods_per_year":12}'
R GET /api/v1.1/admin/run-tests-individual "$U"
R GET /api/v1.1/works/history-individual "$U"
pause
step "17. История расчётов варианта"
MAXL=30 R GET "/api/v1.1/works/history-individual?limit=2" "$S"
pause
step "18. Блок автотестов модуля (20 проверок)"
MAXL=200 R GET /api/v1.1/admin/run-tests-individual "$A" | python3 -c '
import sys; t=sys.stdin.read().split("\n"); print("\n".join(t[:9] + ["        ..."] + t[-14:]))'
pause
step "19. Счётчики"
R GET /api/v1.1/counters
pause
step "20. История коммитов"
printf '\033[1;34m$ git log --oneline\033[0m\n'; git -C "$ROOT" log --oneline
pause

stop_server
git -C "$ROOT" worktree remove --force "$ORIG" >/dev/null 2>&1
clear; echo "Готово. Все 20 шагов выполнены, сервер остановлен."
