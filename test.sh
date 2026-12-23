#!/usr/bin/env bash
# Kiểm tra cấu hình bằng Docker: ./test.sh
set -euo pipefail
cd "$(dirname "$0")"
URL=http://localhost:8096
trap 'docker compose down -t 1 >/dev/null 2>&1' EXIT
fail() { echo "FAIL: $1"; exit 1; }
get() { curl -s -H "Host: $1" "$URL$2"; }
# Gọi API 30 lần, đếm số lần mỗi Backend trả lời
count() { for _ in $(seq 30); do curl -s -w '%{http_code}\n' -H 'Host: my-ecommerce.com' "$URL/api/orders" | paste -sd' ' -; done | sort | uniq -c; }

docker compose up -d >/dev/null 2>&1
curl -s -H 'Host: my-ecommerce.com' --retry 15 --retry-all-errors --retry-delay 1 -o /dev/null "$URL/"
sleep 2

echo "== 1. nginx -t"
docker compose exec -T nginx nginx -t 2>&1

echo "== 2. Định tuyến theo tên miền"
a=$(get admin.my-ecommerce.com /); echo "admin.my-ecommerce.com/ -> $a"; [[ $a == "ADMIN 4000" ]] || fail admin
f=$(get my-ecommerce.com /);       echo "my-ecommerce.com/       -> $f"; [[ $f == "FRONTEND 3000" ]] || fail frontend

echo "== 3. Round Robin: 30 request vào /api/"
c=$(count); echo "$c"
for p in 8080 8081 8082; do grep -Eq "^ *10 BACKEND $p 200$" <<<"$c" || fail "chia tải không đều"; done

echo "== 4. Tắt Backend 8080, gửi tiếp 30 request"
docker compose stop -t 1 api-8080 >/dev/null 2>&1
c=$(count); echo "$c"
total=$(grep -E 'BACKEND 808[12] 200$' <<<"$c" | awk '{s+=$1} END {print s}')
[[ $total == 30 ]] || fail "có request lỗi khi 8080 chết"

echo "== 5. Bật lại 8080, chờ hết fail_timeout"
docker compose start api-8080 >/dev/null 2>&1; sleep 11
c=$(count); echo "$c"
grep -q 'BACKEND 8080 200' <<<"$c" || fail "8080 không được dùng lại"

echo "== PASS"
