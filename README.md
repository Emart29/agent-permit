# Agent Permit

Give an AI agent a narrow, revocable, expiring permission to act for you on Gno.land, and see everything it did or tried to do.

AI agents are starting to hold keys and spend money. Handing an agent your own key gives it everything. Agent Permit is a Gno realm that sits between you and the agent: you deposit GNOT and grant the agent a permit with hard limits, and the realm enforces those limits on every call.

**Demo video (2:27):** https://youtu.be/Xi41YfF_M1A · **Live on testnet:** [onyx-1 realm](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit)

## What a permit controls

| Limit | Meaning |
|---|---|
| Budget | Total ugnot the agent may spend under this permit |
| Per action | Maximum ugnot in a single spend |
| Recipients | Optional allow-list of addresses the agent may pay |
| Scopes | Named non-coin actions the agent may take, e.g. `post:gno.land/r/demo/board` |
| Expiry | Block height after which the permit stops working |
| Rate limit | At most N actions per M blocks |
| Revoke | The owner can stop the permit at any time; it applies to the very next call |

Every attempt is logged. When the agent tries something the permit doesn't allow, the money doesn't move and the attempt is recorded with the reason ("over per-action cap", "recipient not allowed", "rate limit", "expired", "revoked"), so the owner sees what the agent tried, not just what it did.

## Functions

Owner:
- `Deposit()` with ugnot attached: fund your balance in the realm.
- `Withdraw(amount)`: take back unspent ugnot.
- `Grant(agent, label, budget, perAction, recipients, scopes, ttlBlocks, maxActions, windowBlocks) string`: create a permit; `recipients` and `scopes` are comma-separated (empty recipients = anyone).
- `Revoke(id)`.

Agent:
- `Spend(id, to, amount, memo) (bool, string)`: pay from the owner's deposit if allowed; otherwise log the denial and return the reason.
- `Act(id, scope, target, memo) (bool, string)`: record a non-coin action under a granted scope.

Anyone, including other realms:
- `Allowed(id, agent, scope) (bool, string)`: check before letting an agent act.
- `Remaining(id) int64`, `BalanceOf(owner) int64`.

## Pages (gnoweb)

- `/r/<namespace>/agentpermit` overview: totals and recent permits
- `:permit/<id>` one permit with its limits and full audit log
- `:owner/<address>` and `:agent/<address>` lists

## How it differs from Gno session keys

Gno session keys limit which messages a key may send and until when. Agent Permit adds what an owner needs to trust an agent with money: GNOT budgets and per-action caps, a recipient allow-list, rate limits, instant revocation, a public audit log that includes denied attempts, and an `Allowed()` check other realms can call.

## Demo

`demo/agent.py` runs the whole story on a chain through `gnokey`: the owner deposits 3 GNOT and grants a shopping agent a 1 GNOT permit (0.5 GNOT per purchase, one trusted shop, 4 purchases per 50 blocks); the agent works through its list; the owner revokes; the agent tries again. Output from a local node:

```
3. Agent (built-in planner) works through its shopping list
   ALLOWED  rice 5kg     0.40 GNOT
   ALLOWED  eggs x30     0.30 GNOT
   DENIED   new phone    0.90 GNOT  -> over per-action cap
   DENIED   gift card    0.20 GNOT  -> recipient not allowed
   ALLOWED  cooking oil  0.25 GNOT

4. Owner revokes the permit
   agent tries again: DENIED -> revoked
```

The agent's choices come from a built-in planner by default. Set `AGENT_LLM_URL` (any OpenAI-compatible chat endpoint, e.g. a local llama.cpp or Ollama server) and `AGENT_LLM_MODEL` to let a language model decide what to buy; the permit enforces the same limits either way.

Deploy under your own address namespace with `demo/deploy.sh` (see the header for the environment variables).

## Run the tests

```bash
go install github.com/gnolang/gno/gnovm/cmd/gno@<ref>
git clone https://github.com/gnolang/gno.git gnoroot   # standard packages
cd realm && GNOROOT=../gnoroot gno test -v .
```

The CI workflow in `.github/workflows/test.yml` does the same with a pinned gno commit.

## Status

Built for the Gnome Tavern hackathon (Gno.land, 2026).

Live on the onyx-1 testnet: [gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit). Permit 1 there is the demo run above: [its audit log](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit:permit/1).
