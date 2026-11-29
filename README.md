# Agent Permit

Give an AI agent a narrow, revocable, expiring permission to act for you on Gno.land, and see everything it did or tried to do.

AI agents are starting to hold keys and spend money. Handing an agent your own key gives it everything. Agent Permit is a Gno realm that sits between you and the agent: you deposit GNOT and grant the agent a permit with hard limits, and the realm enforces those limits on every call.

**Demo video (2:27):** https://youtu.be/Xi41YfF_M1A · **Live on testnet (current):** [agentpermit/v2](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit/v2) and the example app [bountyboard/v1](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/bountyboard/v1) · v1 from the video: [agentpermit](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit)

## New since the demo video (v2)

- **Apps can build on it:** `Record(id, scope, target, memo)` lets another realm check a permit and write to its audit log in one call. The scope must name the calling realm, so a realm can only use permissions granted for it. Example: [bounty board](examples/bountyboard/board.gno).
- **Bounty board example:** anyone posts a bounty with GNOT in escrow; an agent claims it through its permit; on approval the reward goes to the agent's **owner**, not the agent's wallet. [Live bounty 1](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/bountyboard/v1:1), claimed under [permit 2](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit/v2:permit/2).
- **One-click presets:** `GrantAllowance` (up to N GNOT per window, e.g. per day), `GrantOneTime` (one payment to one recipient), `GrantSubscription` (a fixed amount to one recipient once per period).
- **Per-window spending cap** (`WindowSpend`): limits GNOT per window, not just the number of actions. [Permit 3](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit/v2:permit/3) shows it on testnet: 0.3 GNOT allowed, a second 0.3 GNOT in the same window denied, then denied again after revoke.
- **Action links on every page:** Revoke now, Top up, Withdraw, Spend and the presets open a prefilled transaction form in gnoweb (sign with Adena).
- **Threat model, gas table** (below) and 21 tests (was 12).

## What a permit controls

| Limit | Meaning |
|---|---|
| Budget | Total ugnot the agent may spend under this permit |
| Per action | Maximum ugnot in a single spend |
| Recipients | Optional allow-list of addresses the agent may pay |
| Scopes | Named non-coin actions the agent may take, e.g. `post:gno.land/r/demo/board` |
| Expiry | Block height after which the permit stops working |
| Rate limit | At most N actions per M blocks |
| Window cap | At most N ugnot spent per M blocks (allowance) |
| Revoke | The owner can stop the permit at any time; it applies to the very next call |

Every attempt is logged. When the agent tries something the permit doesn't allow, the money doesn't move and the attempt is recorded with the reason ("over per-action cap", "recipient not allowed", "rate limit", "expired", "revoked"), so the owner sees what the agent tried, not just what it did.

## Functions

Owner:
- `Deposit()` with ugnot attached: fund your balance in the realm.
- `Withdraw(amount)`: take back unspent ugnot.
- `Grant(agent, label, budget, perAction, recipients, scopes, ttlBlocks, maxActions, windowBlocks) string`: create a permit; `recipients` and `scopes` are comma-separated (empty recipients = anyone).
- `Revoke(id)`.
- Presets: `GrantAllowance(agent, label, perWindow, windowBlocks, windows)`, `GrantOneTime(agent, label, to, amount, ttlBlocks)`, `GrantSubscription(agent, label, to, amount, periodBlocks, periods)`.

Agent:
- `Spend(id, to, amount, memo) (bool, string)`: pay from the owner's deposit if allowed; otherwise log the denial and return the reason.
- `Act(id, scope, target, memo) (bool, string)`: record a non-coin action under a granted scope.

Anyone, including other realms:
- `Allowed(id, agent, scope) (bool, string)`: check before letting an agent act.
- `Remaining(id) int64`, `BalanceOf(owner) int64`, `OwnerOf(id) address`.

Other realms (apps):
- `Record(id, scope, target, memo) (bool, string)`: check the permit of the transaction's signer and log the action. `scope` must be `<verb>:<calling realm path>`, so a realm can only use scopes the owner granted for that realm, and a user can't call it directly (agents use `Act`).

## Pages (gnoweb)

- `/r/<namespace>/agentpermit` overview: totals and recent permits
- `:permit/<id>` one permit with its limits and full audit log
- `:owner/<address>` and `:agent/<address>` lists

## Threat model

| Threat | What stops it |
|---|---|
| Agent overspends | Budget, per-action cap and per-window cap are checked before any coin moves; the owner's deposit is the most it can ever reach. |
| Agent pays the wrong party | Recipient allow-list (presets for one-time and subscription payments lock the recipient). |
| Agent loops or is hijacked by a prompt | Rate limit and window cap bound damage per window; the owner revokes and it applies to the next call. |
| Someone else uses the permit | `Spend`/`Act` require the caller to be the permit's agent; `Record` uses the transaction signer. |
| A malicious realm abuses `Record` | The scope must name the calling realm, so realm X can only use scopes granted for X; `Record` refuses direct user calls. |
| Owner can't see what happened | Every attempt, allowed or denied, is logged on chain with the reason; gnoweb pages are public. |
| Reentrancy / partial updates | State is updated before coins are sent, and only `ugnot` deposits are accepted. |
| Markdown injection in labels or memos | User text is escaped before rendering. |

Not covered: the agent's own key can still be stolen (revoke the permit), and limits are in ugnot only.

## Gas (onyx-1, measured)

| Call | Gas used |
|---|---|
| `Deposit` | 4.7 M |
| `Grant` (custom, one scope) | 6.8 M |
| `GrantAllowance` | 5.2–6.5 M |
| `Spend` allowed | 6.7–6.9 M |
| `Spend` denied (logged) | 5.4–5.6 M |
| `Revoke` | 4.1–4.3 M |
| Bounty board `Post` / `Claim` (with `Record`) / `Approve` | 4.3 M / 6.6 M / 5.9 M |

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
GNOROOT=$PWD/gnoroot gno test -v ./realm ./examples/bountyboard   # gnowork.toml makes the board find the realm
```

The CI workflow in `.github/workflows/test.yml` does the same with a pinned gno commit.

## Status

Built for the Gnome Tavern hackathon (Gno.land, 2026).

Current version on onyx-1: [agentpermit/v2](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit/v2) with [bountyboard/v1](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/bountyboard/v1). The video's version: [gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit). Permit 1 there is the demo run above: [its audit log](https://onyx.testnets.gno.land/r/g1uff0jjx9ce4rn5csckda3qqrzeuy4dafjryezc/agentpermit:permit/1).
