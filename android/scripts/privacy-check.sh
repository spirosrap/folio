#!/usr/bin/env bash
# Fails when a tracked file names a private address, a tailnet, a home folder or a key.
set -euo pipefail
cd "$(dirname "$0")/.."
if git ls-files -z | xargs -0 grep -n -I -E '(\.ts\.net[^/]|ts\.net$|/home/|/Users/|192\.168\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|BEGIN (RSA |EC )?PRIVATE KEY)' -- 2>/dev/null \
   | grep -v -E 'box\.example\.ts\.net|scripts/privacy-check\.sh'; then
  echo "privacy check failed: the lines above should not be in the repository" >&2
  exit 1
fi
echo "privacy check passed"
