#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
deps=$(mktemp -d)
trap 'rm -rf "$deps"' EXIT
npm install --ignore-scripts --loglevel=error --no-audit --no-fund --prefix "$deps" \
  playwright-core@1.66.0 typescript@5.9.3 @types/node@24.19.5 >/dev/null
export NODE_PATH
NODE_PATH=$(node -p 'require("node:path").resolve(process.argv[1], "node_modules")' "$deps")
node "$deps/node_modules/typescript/bin/tsc" --noEmit --strict --skipLibCheck --allowImportingTsExtensions \
  --target es2023 --module preserve --moduleResolution bundler --baseUrl "$NODE_PATH" \
  --types node --typeRoots "$NODE_PATH/@types" skills/extract-taste/*.ts bin/test-extract-taste.ts
node --test bin/test-extract-taste.ts
