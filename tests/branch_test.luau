--!strict
-- Run from the repo root: mise exec -- luau tests/branch_test.luau

local branch = require("../lib/branch")

local function eq(got: any, want: any, what: string)
	if got ~= want then
		error(string.format("FAIL: %s\n  got:  %s\n  want: %s", what, tostring(got), tostring(want)), 2)
	end
end

-- normalize: nil means nothing valid is left
local CASES: { { raw: string, want: string? } } = {
	{ raw = "fix login", want = "fix-login" },
	{ raw = "  PLAT-123 add thing  ", want = "PLAT-123-add-thing" },
	{ raw = "feat/PLAT-123", want = "feat/PLAT-123" },
	{ raw = "a\tb\nc", want = "a-b-c" },
	{ raw = "a~b^c:d?e*f[g\\h", want = "abcdefgh" },
	{ raw = "a\1b", want = "ab" },
	{ raw = "a..b", want = "a.b" },
	{ raw = "a...b", want = "a.b" },
	{ raw = "a.~.b", want = "a.b" },
	{ raw = "a@{b", want = "a@b" },
	{ raw = "a//b", want = "a/b" },
	{ raw = "/lead/", want = "lead" },
	{ raw = "-.-x", want = "x" },
	{ raw = "x.lock", want = "x" },
	{ raw = "x.lock.", want = "x" },
	{ raw = "foo.", want = "foo" },
	{ raw = ".lock", want = "lock" },
	{ raw = "", want = nil },
	{ raw = "   ", want = nil },
	{ raw = "-", want = nil },
	{ raw = "...", want = nil },
	{ raw = "~^:", want = nil },
	{ raw = "@", want = nil },
	{ raw = "@{", want = nil },
}

for _, c in CASES do
	eq(branch.normalize(c.raw), c.want, string.format("normalize(%q)", c.raw))
end

local TYPE_FOR: { { issue: string, want: string } } = {
	{ issue = "Bug", want = "fix" },
	{ issue = "bug", want = "fix" },
	{ issue = "Hotfix", want = "hotfix" },
	{ issue = "Story", want = "feat" },
	{ issue = "Task", want = "feat" },
	{ issue = "", want = "feat" },
}
for _, c in TYPE_FOR do
	eq(branch.type_for(c.issue), c.want, string.format("type_for(%q)", c.issue))
end

local CYCLE: { { from: string, want: string } } = {
	{ from = "feat", want = "fix" },
	{ from = "fix", want = "hotfix" },
	{ from = "hotfix", want = "chore" },
	{ from = "chore", want = "feat" },
	{ from = "zzz", want = "feat" },
}
for _, c in CYCLE do
	eq(branch.cycle(c.from), c.want, string.format("cycle(%q)", c.from))
end

eq(branch.name("fix", "PLAT-123", "Login redirect broken!"), "fix/PLAT-123-login-redirect-broken", "name with summary")
eq(branch.name("feat", "PLAT-9", ""), "feat/PLAT-9", "name without summary")
eq(branch.name("feat", "K-1", string.rep("word ", 18)), "feat/K-1-" .. string.rep("word-", 7) .. "word", "name cuts long slug at a dash")
eq(branch.name("fix", "PLAT-1", string.rep("a", 60)), "fix/PLAT-1-" .. string.rep("a", 40), "name hard-cuts a long word")

eq(branch.find_worktree({ { branch = "fix/PLAT-123-x" } }, "PLAT-12"), nil, "find_worktree rejects a longer key number")
eq(branch.find_worktree({ { branch = "feat/PLAT-123-login" } }, "plat-123"), 1, "find_worktree matches case-insensitively")
eq(branch.find_worktree({ { branch = "main" }, { branch = "feat/PLAT-123-x" } }, "PLAT-123"), 2, "find_worktree returns the index")
eq(branch.find_worktree({ { branch = "main" } }, "PLAT-123"), nil, "find_worktree no match")
eq(branch.find_worktree({}, "PLAT-123"), nil, "find_worktree empty list")
eq(branch.find_worktree({ { branch = "PLAT-1234-a-PLAT-123" } }, "PLAT-123"), 1, "find_worktree later occurrence")

print("ok")
