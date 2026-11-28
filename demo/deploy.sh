#!/usr/bin/env bash
# Deploy the realm under the deployer's address namespace.
# usage: KEY=<gnokey name> REMOTE=<rpc> CHAINID=<id> GNOKEY_HOME=<dir> demo/deploy.sh
# The key password is read from $GNOKEY_PASS_FILE (never echoed).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${KEY:?}" "${REMOTE:?}" "${CHAINID:?}" "${GNOKEY_HOME:?}" "${GNOKEY_PASS_FILE:?}"
addr=$(gnokey list --home "$GNOKEY_HOME" | grep " $KEY " | grep -oE 'g1[0-9a-z]{38}' | head -1)
pkgpath="gno.land/r/$addr/agentpermit"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp realm/*.gno "$tmp"/; rm -f "$tmp"/*_test.gno
printf 'module = "%s"\ngno = "0.9"\n' "$pkgpath" > "$tmp/gnomod.toml"
echo "deploying $pkgpath to $CHAINID ($REMOTE)"
gnokey maketx addpkg -pkgpath "$pkgpath" -pkgdir "$tmp" \
  -gas-fee 10000000ugnot -gas-wanted 80000000 -max-deposit 100000000ugnot \
  -broadcast -chainid "$CHAINID" -remote "$REMOTE" -home "$GNOKEY_HOME" \
  -insecure-password-stdin "$KEY" < "$GNOKEY_PASS_FILE"
echo "$pkgpath"
