#!/usr/bin/env bash
# Deploy Agent Permit and the example bounty board under the deployer's namespace.
# usage: KEY=<gnokey name> REMOTE=<rpc> CHAINID=<id> GNOKEY_HOME=<dir> [NAME=agentpermit] demo/deploy.sh
# The key password is read from $GNOKEY_PASS_FILE (never echoed).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${KEY:?}" "${REMOTE:?}" "${CHAINID:?}" "${GNOKEY_HOME:?}" "${GNOKEY_PASS_FILE:?}"
NAME=${NAME:-agentpermit}
BOARD=${BOARD:-bountyboard}
addr=$(gnokey list --home "$GNOKEY_HOME" | grep " $KEY " | grep -oE 'g1[0-9a-z]{38}' | head -1)
permit="gno.land/r/$addr/$NAME"
board="gno.land/r/$addr/$BOARD"

deploy() { # pkgpath srcdir
  local tmp; tmp=$(mktemp -d)
  cp "$2"/*.gno "$tmp"/; rm -f "$tmp"/*_test.gno
  sed -i "s#gno.land/r/nche/agentpermit#$permit#g; s#\"/r/nche/agentpermit\"#\"${permit#gno.land}\"#g" "$tmp"/*.gno
  printf 'module = "%s"\ngno = "0.9"\n' "$1" > "$tmp/gnomod.toml"
  echo "deploying $1 to $CHAINID ($REMOTE)"
  gnokey maketx addpkg -pkgpath "$1" -pkgdir "$tmp" \
    -gas-fee 10000000ugnot -gas-wanted 80000000 -max-deposit 100000000ugnot \
    -broadcast -chainid "$CHAINID" -remote "$REMOTE" -home "$GNOKEY_HOME" \
    -insecure-password-stdin "$KEY" < "$GNOKEY_PASS_FILE"
  rm -rf "$tmp"
}

deploy "$permit" realm
[ "${SKIP_BOARD:-}" = 1 ] || deploy "$board" examples/bountyboard
echo "$permit"; echo "$board"
