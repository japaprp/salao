#!/usr/bin/env bash
set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true ||
      ${LU_QA_DISPOSABLE:-} != true ||
      ${DATABASE_URL:-} != mysql://lu_fixture:luqatest@127.0.0.1:3306/salao_mobile_qa ]]; then
  echo 'Only the disposable Salão da Lu Actions database is permitted.' >&2
  exit 2
fi
test ! -e backend/.env
umask 077
tls=$(mktemp -d "${RUNNER_TEMP:?}/lu-mobile-qa.XXXXXX")
openssl req -new -x509 -nodes -newkey rsa:2048 -days 1 \
  -subj '/CN=Lu QA Temporary CA' -addext 'basicConstraints=critical,CA:TRUE' \
  -keyout "$tls/ca.key" -out "$tls/ca.pem" 2>/dev/null
openssl req -new -nodes -newkey rsa:2048 -subj '/CN=127.0.0.1' \
  -keyout "$tls/server.key" -out "$tls/server.csr" 2>/dev/null
printf '%s\n' 'subjectAltName=IP:127.0.0.1' 'extendedKeyUsage=serverAuth' \
  >"$tls/server.ext"
openssl x509 -req -in "$tls/server.csr" -days 1 -CA "$tls/ca.pem" \
  -CAkey "$tls/ca.key" -CAcreateserial -extfile "$tls/server.ext" \
  -out "$tls/server.pem" 2>/dev/null
rm -f "$tls/ca.key"
echo "LU_QA_CA_B64=$(base64 -w0 "$tls/ca.pem")" >> "$GITHUB_ENV"

(
  cd backend
  npm run prisma:generate
  npm run prisma:migrate:deploy
  npx --no-install ts-node --transpile-only scripts/seed-qa-mobile.ts
  npm run build
  node dist/main > "$tls/backend.log" 2>&1 &
  echo $! > "$tls/backend.pid"
  node scripts/qa-mobile-tls-proxy.cjs "$tls/server.key" "$tls/server.pem" \
    > "$tls/proxy.log" 2>&1 &
  echo $! > "$tls/proxy.pid"
)
for attempt in $(seq 1 45); do
  if curl --fail --silent --max-time 2 --cacert "$tls/ca.pem" \
    https://127.0.0.1:3443/api/health/ready >/dev/null; then
    echo 'Fixture NestJS/MySQL available over verified loopback TLS.'
    exit 0
  fi
  sleep 1
done
echo 'The isolated API did not report readiness.' >&2
exit 1
