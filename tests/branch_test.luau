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

print("ok")
