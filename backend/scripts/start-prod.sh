#!/usr/bin/env bash
# Native (non-Docker) production start on Hostinger VPS (prefer docker-compose.prod.yml)
set -euo pipefail
npx prisma generate
npx prisma migrate deploy
exec node dist/index.js
