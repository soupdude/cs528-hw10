#!/bin/bash
# Step 3: curl demonstrations through the load balancer.
#   GET/POST 200, missing file 404 (GET and POST), 501 for all seven other methods,
#   400 for forbidden countries, and a 200 for an allowed country.
# Every request carries the HW5 headers so its database row has every field.
# Output is also saved to results/curl_output.txt.
#   ./scripts/test_curl.sh
source "$(dirname "$0")/common.sh"
load_outputs
URL="http://$LB_IP"
OUT="$RESULTS/curl_output.txt"
: > "$OUT"

hdrs() {  # hdrs <country>: sets the array H to the client's HW5 headers
  H=(-H "X-country: $1" -H "X-client-IP: 203.0.113.$((RANDOM % 250 + 1))"
     -H "X-gender: Female" -H "X-age: 17-25" -H "X-income: 20k-40k"
     -H "X-time: $(date '+%Y-%m-%d %H'):00:00")
}

pass=0; fail=0
check() {  # check <expected> <description> <curl args...>
  local expected="$1" desc="$2"; shift 2
  local resp status zone
  resp=$(curl -s -i --max-time 10 "$@" || true)
  status=$(printf '%s\n' "$resp" | head -n1 | awk '{print $2}')
  zone=$(printf '%s\n' "$resp" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-zone"{print $2}')
  body=$(printf '%s\n' "$resp" | tr -d '\r' | sed '1,/^$/d' | head -c 60 | tr '\n' ' ')
  if [ "$status" = "$expected" ]; then r=PASS; pass=$((pass+1)); else r=FAIL; fail=$((fail+1)); fi
  {
    printf '$ curl -i'; printf " %q" "$@"; echo
    echo "  [$r] $desc: expected $expected, got ${status:-none}  X-Zone: ${zone:--}  body: ${body:-<none>}"
  } | tee -a "$OUT"
}

echo "== 200 OK" | tee -a "$OUT"
hdrs Canada; check 200 "GET existing file"            "${H[@]}" "$URL/12k-files/5.html"
hdrs Germany; check 200 "GET existing file (txt name)" "${H[@]}" "$URL/file_17.txt"
hdrs Japan; check 200 "POST existing file"           "${H[@]}" -X POST -H 'Content-Type: application/json' -d '{"file":"file_5.txt"}' "$URL/"

echo "== 404 Not Found" | tee -a "$OUT"
hdrs Canada; check 404 "GET missing file"             "${H[@]}" "$URL/12k-files/999999.html"
hdrs Canada; check 404 "POST missing file"            "${H[@]}" -X POST -H 'Content-Type: application/json' -d '{"file":"nope.txt"}' "$URL/"

echo "== 501 Not Implemented" | tee -a "$OUT"
for m in PUT DELETE CONNECT OPTIONS TRACE PATCH; do
  hdrs Canada; check 501 "$m"                         "${H[@]}" -X "$m" "$URL/12k-files/5.html"
done
hdrs Canada; check 501 "HEAD (curl -I, no body)"      "${H[@]}" -I "$URL/12k-files/5.html"

echo "== 400 forbidden country (also sent to Pub/Sub)" | tee -a "$OUT"
hdrs "North Korea"; check 400 "GET from North Korea"         "${H[@]}" "$URL/12k-files/5.html"
hdrs Iran; check 400 "GET from Iran"                "${H[@]}" "$URL/12k-files/6.html"
hdrs Syria; check 400 "POST from Syria"              "${H[@]}" -X POST -H 'Content-Type: application/json' -d '{"file":"file_7.txt"}' "$URL/"

echo "== Both backends answer (new connection per request)" | tee -a "$OUT"
for i in $(seq 1 8); do
  printf '  request %d -> X-Zone: %s\n' "$i" \
    "$(curl -s -o /dev/null -D - --max-time 5 "$URL/healthz" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-zone"{print $2}')"
done | tee -a "$OUT"

echo "== $pass passed, $fail failed" | tee -a "$OUT"
