#!/usr/bin/env bash
# Sobe um servidor privado HTTPS local (loopback 127.0.0.1) com PostgreSQL 16/17 descartável
# (somente socket Unix, sem porta TCP), CA efêmera (TLS 1.2+/1.3) e duas contas sintéticas
# @example.invalid para homologação no Mac.
# Nunca toca o banco pessoal nem grava credenciais reais no repositório.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${DINHEIRO_HML_MODE:-test}"
PORT="${DINHEIRO_HML_PORT:-18443}"

if [[ "$MODE" != "test" && "$MODE" != "production" ]]; then
  echo "Modo inválido: use DINHEIRO_HML_MODE=test ou production." >&2
  exit 1
fi
if ! [[ "$PORT" =~ ^[1-9][0-9]*$ ]] || (( 10#$PORT < 1024 || 10#$PORT > 65535 )); then
  echo "Porta HTTPS inválida: $PORT (use inteiro decimal em 1024..65535)." >&2
  exit 1
fi

export PATH="/opt/homebrew/opt/postgresql@17/bin:/opt/homebrew/opt/postgresql@16/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
for bin in initdb pg_ctl psql openssl node; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Dependência ausente: $bin" >&2; exit 1; }
done

# Limpa variáveis libpq herdadas para evitar qualquer desvio para outro host/banco.
unset PGHOST PGHOSTADDR PGPORT PGDATABASE PGUSER PGPASSWORD PGPASSFILE PGSERVICE PGSERVICEFILE PGOPTIONS PGSSLMODE PGAPPNAME

umask 077
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dinheiro-private-https.XXXXXX")"
chmod 700 "$WORK"
mkdir -p "$WORK/pgdata" "$WORK/sock" "$WORK/tls"

SERVER_PID=""
cleanup() {
  if [[ -n "$SERVER_PID" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  pg_ctl -D "$WORK/pgdata" -m fast stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

# 1. PostgreSQL descartável em socket Unix exclusivo dentro de $WORK (sem escuta TCP)
PG_VERSION="$(psql --version)"
initdb -D "$WORK/pgdata" --auth-local=trust --username=dinheiro_hml --encoding=UTF8 --locale=C >/dev/null
pg_ctl -D "$WORK/pgdata" -l "$WORK/pg.log" -o "-h '' -k $WORK/sock" start >/dev/null
psql -X -h "$WORK/sock" -U dinheiro_hml -d postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE dinheiro_hml;" >/dev/null

export DATABASE_URL="postgresql://dinheiro_hml@localhost/dinheiro_hml?host=${WORK}/sock&schema=public"
export JWT_SECRET="$(openssl rand -hex 32)"
export JWT_REFRESH_SECRET="$(openssl rand -hex 32)"

(cd "$REPO_ROOT" && npx --yes pnpm@8.15.0 --filter api db:migrate:prod >/dev/null)
if [[ ! -f "$REPO_ROOT/apps/api/dist/routes/auth.routes.js" ]]; then
  (cd "$REPO_ROOT" && npx --yes pnpm@8.15.0 --filter api build >/dev/null)
fi

# 2. CA efêmera e certificado TLS com SAN para 127.0.0.1 e localhost
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$WORK/tls/ca.key" -out "$WORK/tls/ca.pem" -days 7 \
  -subj "/CN=Dinheiro Local Private HML CA/O=Dinheiro HML" 2>/dev/null

cat > "$WORK/tls/san.cnf" <<'EOF'
[req]
distinguished_name = dn
req_extensions = v3_req
prompt = no
[dn]
CN = 127.0.0.1
[v3_req]
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = IP:127.0.0.1,DNS:localhost
EOF

openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$WORK/tls/server.key" -out "$WORK/tls/server.csr" -config "$WORK/tls/san.cnf" 2>/dev/null
openssl x509 -req -in "$WORK/tls/server.csr" -CA "$WORK/tls/ca.pem" -CAkey "$WORK/tls/ca.key" -CAcreateserial \
  -out "$WORK/tls/server.pem" -days 7 -extfile "$WORK/tls/san.cnf" -extensions v3_req 2>/dev/null
chmod 600 "$WORK/tls/ca.key" "$WORK/tls/server.key"

PASS_A="${DINHEIRO_HML_PASS_A:-$(openssl rand -hex 12)}"
PASS_B="${DINHEIRO_HML_PASS_B:-$(openssl rand -hex 12)}"
printf "hml-a@example.invalid %s\nhml-b@example.invalid %s\n" "$PASS_A" "$PASS_B" > "$WORK/credentials.txt"
chmod 600 "$WORK/credentials.txt"

# 3. Servidor Express HTTPS com massa sintética @example.invalid (signup desabilitado)
cat > "$WORK/server.mjs" <<'EOF'
import fs from 'node:fs';
import https from 'node:https';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { createRequire } from 'node:module';

const repoRoot = process.env.DINHEIRO_REPO_ROOT;
const apiDist = path.join(repoRoot, 'apps/api/dist');
const requireFromApi = createRequire(path.join(repoRoot, 'apps/api/package.json'));
const express = requireFromApi('express');
const helmet = requireFromApi('helmet');
const cookieParser = requireFromApi('cookie-parser');
const bcrypt = requireFromApi('bcrypt');

const load = (rel) => import(pathToFileURL(path.join(apiDist, rel)).href);
const unwrap = (m) => m?.default?.default ?? m?.default ?? m;

const { prisma } = await load('utils/prisma.js');
const authRoutes = unwrap(await load('routes/auth.routes.js'));
const accountRoutes = unwrap(await load('routes/account.routes.js'));
const transactionRoutes = unwrap(await load('routes/transaction.routes.js'));
const investmentRoutes = unwrap(await load('routes/investment.routes.js'));
const goalRoutes = unwrap(await load('routes/goal.routes.js'));
const analyticsRoutes = unwrap(await load('routes/analytics.routes.js'));
const wealthRoutes = unwrap(await load('routes/wealth.routes.js'));
const { errorHandler, notFoundHandler } = await load('middleware/errorHandler.js');

const hashA = await bcrypt.hash(process.env.DINHEIRO_HML_PASS_A, 10);
const hashB = await bcrypt.hash(process.env.DINHEIRO_HML_PASS_B, 10);

const userA = await prisma.user.create({
  data: { email: 'hml-a@example.invalid', passwordHash: hashA, name: 'Titular Sintético A' },
});
await prisma.user.create({
  data: { email: 'hml-b@example.invalid', passwordHash: hashB, name: 'Titular Sintético B' },
});

const checking = await prisma.account.create({
  data: { userId: userA.id, name: 'Conta Corrente Sintética', type: 'CHECKING', currency: 'BRL', initialBalance: 1200, currentBalance: 1200, isActive: true },
});
const brokerage = await prisma.account.create({
  data: { userId: userA.id, name: 'Corretora Sintética BRL', type: 'INVESTMENT', currency: 'BRL', initialBalance: 3000, currentBalance: 3000, isActive: true },
});
await prisma.account.create({
  data: { userId: userA.id, name: 'Conta Exterior Sintética', type: 'CHECKING', currency: 'USD', initialBalance: 250, currentBalance: 250, isActive: true },
});
await prisma.investment.create({
  data: {
    userId: userA.id, accountId: brokerage.id, type: 'FUND', name: 'Fundo Horizonte', ticker: 'HORIZ11',
    quantity: 100, averagePrice: 30, totalInvested: 3000, acquisitionCurrency: 'BRL',
    acquisitionDate: new Date('2026-01-15T00:00:00Z'), institution: 'Corretora Sintética BRL',
  },
});

if (process.env.NODE_ENV === 'test') {
  process.env.DINHEIRO_IRPF_TEST_USER_ID = userA.id;
  process.env.DINHEIRO_LIQUIDITY_TEST_USER_ID = userA.id;
  process.env.DINHEIRO_LIQUIDITY_TEST_SNAPSHOT = JSON.stringify({
    owner: userA.id, asOf: '2026-12-18', currency: 'BRL', coverageReady: true, issues: [],
    liquidAccounts: [{ id: checking.id, name: checking.name, kind: 'CHECKING', currency: 'BRL', balance: '100000.00' }],
    commitments: [{ id: 'com-viagem', name: 'Reserva viagem sintética', accountId: checking.id, currency: 'BRL', amount: '20000.00' }],
    months: [
      { month: '2026-09', complete: true, entries: [{ id: 'exp-1', date: '2026-09-10', description: 'Moradia sintética', amount: '40000.00', currency: 'BRL', kind: 'essential' }] },
      { month: '2026-10', complete: true, entries: [{ id: 'exp-2', date: '2026-10-10', description: 'Alimentação sintética', amount: '40000.00', currency: 'BRL', kind: 'essential' }] },
      { month: '2026-11', complete: true, entries: [
        { id: 'exp-3', date: '2026-11-10', description: 'Saúde sintética', amount: '40000.01', currency: 'BRL', kind: 'essential' },
        { id: 'exp-4', date: '2026-11-15', description: 'Transferência interna sintética', amount: '5000.00', currency: 'BRL', kind: 'internal_transfer' },
      ] },
    ],
    ptax: { date: '2026-12-18', version: 'ptax-hml-1', rate: '5.50' },
  });
}

const app = express();
app.use(helmet());
app.use(express.json({ limit: '10mb' }));
app.use(cookieParser());
app.get('/health', (_req, res) => res.status(200).json({ status: 'ok', env: process.env.NODE_ENV, tls: true }));
// Bloqueia criação de novas contas no servidor sintético de homologação.
app.post('/api/auth/signup', (_req, res) => {
  res.status(403).json({ status: 'error', message: 'Cadastro desabilitado no servidor sintético de homologação.' });
});
app.use('/api/auth', authRoutes);
app.use('/api/accounts', accountRoutes);
app.use('/api/transactions', transactionRoutes);
app.use('/api/investments', investmentRoutes);
app.use('/api/goals', goalRoutes);
app.use('/api/analytics', analyticsRoutes);
app.use('/api/wealth', wealthRoutes);
app.use(notFoundHandler);
app.use(errorHandler);

const tlsDir = process.env.DINHEIRO_TLS_DIR;
const server = https.createServer({
  key: fs.readFileSync(path.join(tlsDir, 'server.key')),
  cert: fs.readFileSync(path.join(tlsDir, 'server.pem')),
  minVersion: 'TLSv1.2',
}, app);

const port = parseInt(process.env.PORT, 10);
server.listen(port, '127.0.0.1', () => {
  console.log(`Servidor privado HTTPS pronto em https://127.0.0.1:${port}/api (modo=${process.env.NODE_ENV})`);
  console.log(`PostgreSQL descartável (socket Unix): ${process.env.DINHEIRO_PG_VERSION}`);
  console.log(`CA efêmera: ${path.join(tlsDir, 'ca.pem')}`);
  console.log(`Credenciais sintéticas efêmeras (chmod 600, removidas ao sair): ${path.join(path.dirname(tlsDir), 'credentials.txt')}`);
});

for (const sig of ['SIGINT', 'SIGTERM']) {
  process.on(sig, () => server.close(async () => { await prisma.$disconnect(); process.exit(0); }));
}
EOF

# Executa dentro de $WORK para que logs do Winston sejam removidos no cleanup.
(cd "$WORK" && NODE_ENV="$MODE" PORT="$PORT" DINHEIRO_REPO_ROOT="$REPO_ROOT" DINHEIRO_TLS_DIR="$WORK/tls" \
  DINHEIRO_PG_VERSION="$PG_VERSION" \
  DINHEIRO_HML_PASS_A="$PASS_A" DINHEIRO_HML_PASS_B="$PASS_B" \
  exec node "$WORK/server.mjs") &
SERVER_PID=$!
wait "$SERVER_PID"
