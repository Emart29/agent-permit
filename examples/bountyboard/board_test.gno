package bountyboard

import (
	"chain"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	agentpermit "gno.land/r/nche/agentpermit"
)

var (
	poster = testutils.TestAddress("poster")
	human  = testutils.TestAddress("human")
	bot    = testutils.TestAddress("bot")
	rogue  = testutils.TestAddress("rogue")
	board  = chain.PackageAddress("gno.land/r/nche/bountyboard")
	scope  = "claim:gno.land/r/nche/bountyboard"
)

func user(a address, send int64) {
	testing.SetOriginCaller(a)
	c := chain.Coins{}
	if send > 0 {
		c = chain.NewCoins(chain.NewCoin("ugnot", send))
		testing.IssueCoins(board, c)
	}
	testing.SetOriginSend(c)
}

func TestClaimThroughPermit(cur realm, t *testing.T) {
	user(poster, 2_000_000)
	testing.SetRealm(testing.NewUserRealm(poster))
	id := Post(cross(cur), "summarise issue #42")

	// the human grants their bot a permit scoped to this board
	user(human, 0)
	testing.SetRealm(testing.NewUserRealm(human))
	pid := agentpermit.Grant(cross(cur), bot, "bounty hunter", 0, 0, "", scope, 100, 0, 0)

	// someone else's agent cannot use it
	user(rogue, 0)
	testing.SetRealm(testing.NewUserRealm(rogue))
	ok, reason := Claim(cross(cur), id, pid, "stolen")
	uassert.False(t, ok)
	uassert.Equal(t, "not this permit's agent", reason)

	user(bot, 0)
	testing.SetRealm(testing.NewUserRealm(bot))
	ok, reason = Claim(cross(cur), id, pid, "summary at gist/abc")
	uassert.True(t, ok, reason)

	user(poster, 0)
	testing.SetRealm(testing.NewUserRealm(poster))
	Approve(cross(cur), id)
	b := mustGet(id)
	uassert.Equal(t, "paid", b.State)
	uassert.Equal(t, human, b.PaidTo) // reward goes to the agent's owner
}

func TestRevokedPermitCannotClaim(cur realm, t *testing.T) {
	user(poster, 1_000_000)
	testing.SetRealm(testing.NewUserRealm(poster))
	id := Post(cross(cur), "translate README")
	user(human, 0)
	testing.SetRealm(testing.NewUserRealm(human))
	pid := agentpermit.Grant(cross(cur), bot, "bounty hunter", 0, 0, "", scope, 100, 0, 0)
	agentpermit.Revoke(cross(cur), pid)
	user(bot, 0)
	testing.SetRealm(testing.NewUserRealm(bot))
	ok, reason := Claim(cross(cur), id, pid, "done")
	uassert.False(t, ok)
	uassert.Equal(t, "revoked", reason)
	uassert.Equal(t, "open", mustGet(id).State)
}

func TestScopeMustBeGranted(cur realm, t *testing.T) {
	user(poster, 1_000_000)
	testing.SetRealm(testing.NewUserRealm(poster))
	id := Post(cross(cur), "fix typo")
	user(human, 0)
	testing.SetRealm(testing.NewUserRealm(human))
	pid := agentpermit.Grant(cross(cur), bot, "spend only", 10, 10, "", "", 100, 0, 0)
	user(bot, 0)
	testing.SetRealm(testing.NewUserRealm(bot))
	ok, reason := Claim(cross(cur), id, pid, "done")
	uassert.False(t, ok)
	uassert.Equal(t, "scope not granted: "+scope, reason)
}
