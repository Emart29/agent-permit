#!/usr/bin/env python3
"""Agent Permit demo: an owner grants a shopping agent a narrow permit,
the agent tries to buy things, and the realm enforces the limits.

The "agent" decides what to buy from a shopping list. By default it uses a
small built-in planner so the demo runs anywhere. Set AGENT_LLM_URL (an
OpenAI-compatible /v1/chat/completions endpoint, e.g. a local llama.cpp or
Ollama server) and AGENT_LLM_MODEL to let a language model choose instead.

Everything that matters happens on chain through gnokey: deposits, the grant,
each spend attempt (allowed or denied, with the reason), and the revoke.

usage:
  REMOTE=localhost:26657 CHAINID=dev GNOKEY_HOME=... GNOKEY_PASS_FILE=... \
  OWNER_KEY=agentpermit-deployer AGENT_KEY=demo-agent python3 demo/agent.py
"""
import json
import os
import re
import subprocess
import sys
import urllib.request

REMOTE = os.environ.get("REMOTE", "localhost:26657")
CHAINID = os.environ.get("CHAINID", "dev")
HOME = os.environ["GNOKEY_HOME"]
PASS_FILE = os.environ["GNOKEY_PASS_FILE"]
OWNER = os.environ.get("OWNER_KEY", "agentpermit-deployer")
AGENT = os.environ.get("AGENT_KEY", "demo-agent")
GAS = ["-gas-fee", os.environ.get("GAS_FEE", "1000000ugnot"), "-gas-wanted", "20000000"]

GNOT = 1_000_000  # ugnot

# A grocery shop the owner trusts, and one the owner never approved.
SHOP = os.environ.get("SHOP_ADDR", "g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5")  # test1 address
UNKNOWN = os.environ.get("UNKNOWN_ADDR", "g1us8428u2a5satrlxzagqqa5m6vmuze025anjlj")

CATALOG = [
    {"item": "rice 5kg", "price": 0.4, "shop": SHOP},
    {"item": "eggs x30", "price": 0.3, "shop": SHOP},
    {"item": "new phone", "price": 0.9, "shop": SHOP},  # over the per-purchase cap
    {"item": "gift card", "price": 0.2, "shop": UNKNOWN},  # shop not on the allow-list
    {"item": "cooking oil", "price": 0.25, "shop": SHOP},
]


def addr_of(key):
    out = subprocess.run(["gnokey", "list", "--home", HOME], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if f" {key} " in line:
            return re.search(r"g1[0-9a-z]{38}", line).group(0)
    sys.exit(f"key {key} not found")


def call(key, pkgpath, func, *args, send=None):
    cmd = ["gnokey", "maketx", "call", "-pkgpath", pkgpath, "-func", func]
    for a in args:
        cmd += ["-args", str(a)]
    if send:
        cmd += ["-send", send]
    cmd += GAS + ["-broadcast", "-chainid", CHAINID, "-remote", REMOTE,
                  "-home", HOME, "-insecure-password-stdin", key]
    with open(PASS_FILE) as pw:
        r = subprocess.run(cmd, stdin=pw, capture_output=True, text=True)
    out = r.stdout + r.stderr
    if r.returncode != 0:
        msg = re.findall(r"(?:panic|Exception|error)[^\n]*", out)
        raise RuntimeError(msg[-1] if msg else out[-400:])
    return out


def parse_result(out):
    """Spend/Act return (bool, string); gnokey prints e.g. (true bool) ("" string)."""
    ok = "(true bool)" in out
    m = re.search(r'\("((?:[^"\\]|\\.)*)" string\)', out)
    return ok, (m.group(1) if m else "")


def render(pkgpath, path=""):
    r = subprocess.run(["gnokey", "query", "vm/qrender", "-data", f"{pkgpath}:{path}",
                        "-remote", REMOTE], capture_output=True, text=True)
    return r.stdout.split("data:", 1)[-1].strip()


def plan_with_llm(budget_left, cap):
    """Ask a language model which catalog items to buy, in order."""
    url = os.environ.get("AGENT_LLM_URL")
    if not url:
        return None
    prompt = (
        "You are a household shopping agent. Choose items to buy from this catalog, in order. "
        f"Remaining budget {budget_left:.2f} GNOT, max {cap:.2f} GNOT per purchase is what the owner said, "
        "but you may try anything; the permit will refuse what isn't allowed. "
        'Reply with JSON only: {"buy": ["item", ...]}.\n' + json.dumps(CATALOG)
    )
    body = {"model": os.environ.get("AGENT_LLM_MODEL", "local"),
            "messages": [{"role": "user", "content": prompt}], "temperature": 0}
    req = urllib.request.Request(url, data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    text = json.loads(urllib.request.urlopen(req, timeout=120).read())["choices"][0]["message"]["content"]
    names = json.loads(text[text.find("{"): text.rfind("}") + 1])["buy"]
    return [c for n in names for c in CATALOG if c["item"] == n]


def main():
    owner, agent = addr_of(OWNER), addr_of(AGENT)
    pkg = os.environ.get("PKGPATH", f"gno.land/r/{owner}/agentpermit")
    print(f"realm  {pkg}\nowner  {owner}\nagent  {agent}\n")

    print("1. Owner deposits 3 GNOT into the realm")
    call(OWNER, pkg, "Deposit", send=f"{3 * GNOT}ugnot")

    print("2. Owner grants the agent a permit: 1 GNOT budget, 0.5 GNOT per purchase,")
    print("   only the trusted shop, 1000 blocks, at most 4 purchases per 50 blocks")
    out = call(OWNER, pkg, "Grant", agent, "weekly groceries", 1 * GNOT, GNOT // 2,
               SHOP, "", 1000, 4, 50)
    pid = re.search(r'\("(\d+)" string\)', out).group(1)
    print(f"   permit id {pid}\n")

    plan = plan_with_llm(1.0, 0.5) or CATALOG
    who = "language model" if os.environ.get("AGENT_LLM_URL") else "built-in planner"
    print(f"3. Agent ({who}) works through its shopping list")
    for c in plan:
        ok, reason = parse_result(call(AGENT, pkg, "Spend", pid, c["shop"], int(c["price"] * GNOT), c["item"]))
        print(f"   {'ALLOWED' if ok else 'DENIED '}  {c['item']:<12} {c['price']:.2f} GNOT"
              + ("" if ok else f"  -> {reason}"))

    print("\n4. Owner revokes the permit")
    call(OWNER, pkg, "Revoke", pid)
    ok, reason = parse_result(call(AGENT, pkg, "Spend", pid, SHOP, int(0.1 * GNOT), "one more thing"))
    print(f"   agent tries again: {'ALLOWED' if ok else 'DENIED'} -> {reason}\n")

    print(f"5. Public audit log ({pkg.removeprefix('gno.land')}:permit/{pid})\n")
    print(render(pkg, f"permit/{pid}"))


if __name__ == "__main__":
    main()
