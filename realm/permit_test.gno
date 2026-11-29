package agentpermit

import (
	"chain"
	"chain/runtime"
	"strings"
	"testing"

	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/p/nt/urequire/v0"
)

var (
	owner  = testutils.TestAddress("owner")
	agent  = testutils.TestAddress("agent")
	shop   = testutils.TestAddress("shop")
	other  = testutils.TestAddress("other")
	realmA = chain.PackageAddress("gno.land/r/nche/agentpermit")
)

// as prepares origin caller/send for a and returns the user realm; callers
// must pass it to testing.SetRealm in the same function that makes the call.
func as(a address, send int64) runtime.Realm {
	testing.SetOriginCaller(a)
	if send > 0 {
		c := chain.NewCoins(chain.NewCoin("ugnot", send))
		testing.SetOriginSend(c)
		testing.IssueCoins(realmA, c)
	} else {
		testing.SetOriginSend(chain.Coins{})
	}
	return testing.NewUserRealm(a)
}

func reset() {
	permits = avl.NewTree()
	byOwner = avl.NewTree()
	byAgent = avl.NewTree()
	balances = avl.NewTree()
	nextID = 1
	totalSpent = 0
	totalDeny = 0
}

func setup(cur realm, t *testing.T, recipients, scopes string, maxActions int, window int64) string {
	reset()
	testing.SetRealm(as(owner, 10_000_000))
	Deposit(cross(cur))
	testing.SetRealm(as(owner, 0))
	return Grant(cross(cur), agent, "groceries", 3_000_000, 1_000_000, recipients, scopes, 100, maxActions, window)
}

func TestSpendWithinLimits(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(agent, 0))
	ok, reason := Spend(cross(cur), id, shop, 800_000, "milk")
	uassert.True(t, ok, reason)
	uassert.Equal(t, int64(800_000), mustGet(id).Spent)
	uassert.Equal(t, int64(9_200_000), BalanceOf(owner))
	uassert.Equal(t, int64(2_200_000), Remaining(id))
}

func TestDeniedAttemptsAreLogged(cur realm, t *testing.T) {
	id := setup(cur, t, shop.String(), "", 0, 0)
	testing.SetRealm(as(agent, 0))
	ok, reason := Spend(cross(cur), id, shop, 1_500_000, "too big")
	uassert.False(t, ok)
	uassert.Equal(t, "over per-action cap", reason)
	ok, reason = Spend(cross(cur), id, other, 100, "wrong shop")
	uassert.False(t, ok)
	uassert.Equal(t, "recipient not allowed", reason)
	p := mustGet(id)
	uassert.Equal(t, 2, len(p.Log))
	uassert.Equal(t, int64(0), p.Spent)
	uassert.Equal(t, 2, totalDeny)
}

func TestBudgetCap(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(agent, 0))
	for i := 0; i < 3; i++ {
		ok, r := Spend(cross(cur), id, shop, 1_000_000, "")
		uassert.True(t, ok, r)
	}
	ok, reason := Spend(cross(cur), id, shop, 1, "")
	uassert.False(t, ok)
	uassert.Equal(t, "over budget", reason)
}

func TestRevokeIsImmediate(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(owner, 0))
	Revoke(cross(cur), id)
	testing.SetRealm(as(agent, 0))
	ok, reason := Spend(cross(cur), id, shop, 10, "")
	uassert.False(t, ok)
	uassert.Equal(t, "revoked", reason)
	allowed, _ := Allowed(id, agent, "spend")
	uassert.False(t, allowed)
}

func TestOnlyOwnerRevokes(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(agent, 0))
	uassert.AbortsWithMessage(t, cur, "only the owner can revoke", func() {
		Revoke(cross(cur), id)
	})
}

func TestOnlyAgentSpends(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(other, 0))
	uassert.AbortsWithMessage(t, cur, "only the permit's agent can use it", func() {
		Spend(cross(cur), id, other, 10, "")
	})
}

func TestExpiry(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SkipHeights(100)
	testing.SetRealm(as(agent, 0))
	ok, reason := Spend(cross(cur), id, shop, 10, "")
	uassert.False(t, ok)
	uassert.Equal(t, "expired", reason)
}

func TestRateLimit(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 2, 10)
	testing.SetRealm(as(agent, 0))
	ok, _ := Spend(cross(cur), id, shop, 10, "")
	uassert.True(t, ok)
	ok, _ = Spend(cross(cur), id, shop, 10, "")
	uassert.True(t, ok)
	ok, reason := Spend(cross(cur), id, shop, 10, "")
	uassert.False(t, ok)
	uassert.True(t, strings.HasPrefix(reason, "rate limit"), reason)
	testing.SkipHeights(10)
	ok, reason = Spend(cross(cur), id, shop, 10, "")
	uassert.True(t, ok, reason)
}

func TestOwnerBalanceGuard(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(owner, 0))
	Withdraw(cross(cur), 9_500_000)
	testing.SetRealm(as(agent, 0))
	ok, reason := Spend(cross(cur), id, shop, 600_000, "")
	uassert.False(t, ok)
	uassert.Equal(t, "owner balance too low", reason)
	uassert.Equal(t, int64(500_000), Remaining(id))
}

func TestScopedActions(cur realm, t *testing.T) {
	id := setup(cur, t, "", "post:gno.land/r/demo/board", 0, 0)
	testing.SetRealm(as(agent, 0))
	ok, r := Act(cross(cur), id, "post:gno.land/r/demo/board", "thread 4", "weekly summary")
	uassert.True(t, ok, r)
	ok, r = Act(cross(cur), id, "vote:gno.land/r/gov/dao", "prop 9", "")
	uassert.False(t, ok)
	uassert.Equal(t, "scope not granted: vote:gno.land/r/gov/dao", r)
	a, _ := Allowed(id, agent, "post:gno.land/r/demo/board")
	uassert.True(t, a)
	a, why := Allowed(id, other, "post:gno.land/r/demo/board")
	uassert.False(t, a)
	uassert.Equal(t, "not this permit's agent", why)
}

func TestGrantValidation(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(as(owner, 0))
	uassert.AbortsWithMessage(t, cur, "per-action cap cannot exceed the budget", func() {
		Grant(cross(cur), agent, "x", 10, 20, "", "", 10, 0, 0)
	})
	uassert.AbortsWithMessage(t, cur, "agent must differ from owner", func() {
		Grant(cross(cur), owner, "x", 10, 5, "", "", 10, 0, 0)
	})
	uassert.AbortsWithMessage(t, cur, "ttlBlocks must be positive", func() {
		Grant(cross(cur), agent, "x", 10, 5, "", "", 0, 0, 0)
	})
}

func TestRender(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(agent, 0))
	Spend(cross(cur), id, shop, 250_000, "bread | eggs")
	Spend(cross(cur), id, shop, 5_000_000, "tv")
	home := Render("")
	urequire.True(t, strings.Contains(home, "groceries"), home)
	page := Render("permit/" + id)
	uassert.True(t, strings.Contains(page, "0.25 GNOT"), page)
	uassert.True(t, strings.Contains(page, "**denied:** over per-action cap"), page)
	uassert.True(t, strings.Contains(page, "bread \\| eggs"), page)
	uassert.True(t, strings.Contains(Render("owner/"+owner.String()), "groceries"))
	uassert.True(t, strings.Contains(page, "$help&func=Revoke&id="+id), page)
	uassert.True(t, strings.Contains(home, "$help&func=GrantAllowance"), home)
}

func depositAs(cur realm, a address, amt int64) {
	testing.SetRealm(as(a, amt))
	Deposit(cross(cur))
}

func TestAllowancePreset(cur realm, t *testing.T) {
	reset()
	depositAs(cur, owner, 10_000_000)
	testing.SetRealm(as(owner, 0))
	id := GrantAllowance(cross(cur), agent, "daily", 1_000_000, 10, 3)
	p := mustGet(id)
	uassert.Equal(t, int64(3_000_000), p.Budget)
	testing.SetRealm(as(agent, 0))
	ok, r := Spend(cross(cur), id, shop, 600_000, "")
	uassert.True(t, ok, r)
	ok, r = Spend(cross(cur), id, other, 400_000, "")
	uassert.True(t, ok, r)
	ok, r = Spend(cross(cur), id, shop, 1, "") // window used up
	uassert.False(t, ok)
	uassert.Equal(t, "over 1000000 ugnot per 10 blocks", r)
	testing.SkipHeights(10) // next window
	ok, r = Spend(cross(cur), id, shop, 1_000_000, "")
	uassert.True(t, ok, r)
}

func TestOneTimePreset(cur realm, t *testing.T) {
	reset()
	depositAs(cur, owner, 5_000_000)
	testing.SetRealm(as(owner, 0))
	id := GrantOneTime(cross(cur), agent, "pay invoice", shop, 2_000_000, 50)
	testing.SetRealm(as(agent, 0))
	ok, r := Spend(cross(cur), id, other, 2_000_000, "")
	uassert.False(t, ok)
	uassert.Equal(t, "recipient not allowed", r)
	ok, r = Spend(cross(cur), id, shop, 2_000_000, "")
	uassert.True(t, ok, r)
	ok, r = Spend(cross(cur), id, shop, 1, "")
	uassert.False(t, ok) // budget gone and one action per permit
}

func TestSubscriptionPreset(cur realm, t *testing.T) {
	reset()
	depositAs(cur, owner, 5_000_000)
	testing.SetRealm(as(owner, 0))
	id := GrantSubscription(cross(cur), agent, "hosting", shop, 500_000, 20, 3)
	uassert.Equal(t, int64(1_500_000), mustGet(id).Budget)
	testing.SetRealm(as(agent, 0))
	ok, r := Spend(cross(cur), id, shop, 500_000, "month 1")
	uassert.True(t, ok, r)
	ok, r = Spend(cross(cur), id, shop, 500_000, "again too soon")
	uassert.False(t, ok)
	uassert.True(t, strings.HasPrefix(r, "rate limit"), r)
	testing.SkipHeights(20)
	ok, r = Spend(cross(cur), id, shop, 500_000, "month 2")
	uassert.True(t, ok, r)
	testing.SkipHeights(40) // past 3 periods
	ok, r = Spend(cross(cur), id, shop, 500_000, "late")
	uassert.False(t, ok)
	uassert.Equal(t, "expired", r)
}

func TestBoundaries(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 0, 0)
	testing.SetRealm(as(agent, 0))
	ok, r := Spend(cross(cur), id, shop, 0, "")
	uassert.False(t, ok)
	uassert.Equal(t, "amount must be positive", r)
	ok, r = Spend(cross(cur), id, shop, 1_000_000, "exactly the cap") // == per-action cap is fine
	uassert.True(t, ok, r)
	testing.SkipHeights(99) // last valid block is CreatedAt+99
	ok, r = Spend(cross(cur), id, shop, 10, "")
	uassert.True(t, ok, r)
	testing.SkipHeights(1)
	ok, r = Spend(cross(cur), id, shop, 10, "")
	uassert.Equal(t, "expired", r)
}

func TestRevokeMidWindow(cur realm, t *testing.T) {
	id := setup(cur, t, "", "", 5, 100)
	testing.SetRealm(as(agent, 0))
	ok, _ := Spend(cross(cur), id, shop, 10, "")
	uassert.True(t, ok)
	testing.SetRealm(as(owner, 0))
	Revoke(cross(cur), id)
	uassert.AbortsWithMessage(t, cur, "already revoked", func() { Revoke(cross(cur), id) })
	testing.SetRealm(as(agent, 0))
	ok, r := Spend(cross(cur), id, shop, 10, "")
	uassert.False(t, ok)
	uassert.Equal(t, "revoked", r)
}

func TestRecordNeedsRealm(cur realm, t *testing.T) {
	id := setup(cur, t, "", "claim:gno.land/r/demo/bounties", 0, 0)
	testing.SetRealm(as(agent, 0))
	uassert.AbortsWithMessage(t, cur, "Record is for realms; agents call Act", func() {
		Record(cross(cur), id, "claim:gno.land/r/demo/bounties", "1", "")
	})
}
