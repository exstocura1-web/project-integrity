#!/usr/bin/env bash
set -euo pipefail

cd /opt/openclaw-taplio

docker compose -f docker-compose.yml -f docker-compose.proxy.yml pull
docker compose -f docker-compose.yml -f docker-compose.proxy.yml up -d --remove-orphans
docker image prune -f

echo "Update complete."
docker compose -f docker-compose.yml -f docker-compose.proxy.yml ps
