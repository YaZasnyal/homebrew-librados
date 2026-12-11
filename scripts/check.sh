#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

ruby -c Formula/librados.rb
for script in scripts/*.sh; do
    sh -n "$script"
done
bash -n docker/cluster.sh

if docker compose version >/dev/null 2>&1; then
    docker compose -f compose.yaml config --quiet
elif command -v docker-compose >/dev/null 2>&1; then
    docker-compose -f compose.yaml config --quiet
else
    echo 'Docker Compose is required for static validation (no running daemon needed).' >&2
    exit 1
fi

echo 'PASS: formula Ruby syntax, shell syntax and Compose configuration'
