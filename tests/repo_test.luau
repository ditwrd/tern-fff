--!strict
-- Run from repo root: mise exec -- luau tests/repo_test.luau
-- A fake runner and decoder stand in for tern.process and tern.json, so no `wt`
-- or `gh` binary is needed.

local repo = require("../lib/repo")

local failures = 0

local function check(name: string, cond: boolean, detail: string?)
	if not cond then
		failures += 1
		print("FAIL: " .. name .. (if detail then " (" .. detail .. ")" else ""))
	end
end

local function eq(name: string, got: any, want: any)
	check(name, got == want, "got " .. tostring(got) .. " want " .. tostring(want))
end

type Result = { status: number?, stdout: string?, stderr: string?, timed_out: boolean? }
type Opts = { timeout_ms: number, cwd: string? }

-- Decoded documents, keyed by the stdout text the fake runner returns.
local DOCS: { [string]: any } = {
	WT = {
		repo = { default_branch = "main", forge = { name = "github" } },
		items = {
			{
				branch = "main",
				head = { subject = "init" },
				worktree = { path = "/r/main", main = true, current = false, previous = false, detached = false },
			},
			{
				branch = "feat",
				head = { subject = "work" },
				worktree = { path = "/r/feat", main = false, current = true, previous = false, detached = false },
			},
		},
	},
	NOMAIN = {
		repo = { default_branch = "main", forge = { name = "github" } },
		items = {
			{
				branch = "feat",
				head = { subject = "work" },
				worktree = { path = "/r/feat", main = false, current = true, previous = false, detached = false },
			},
		},
	},
	PRS = {
		{
			number = 12,
			title = "Fix login",
			headRefName = "feat",
			author = { login = "ana" },
			isDraft = false,
			url = "https://example.test/12",
			isCrossRepository = false,
		},
	},
}

local function decode(text: string): any
	if text == "MALFORMED" then
		error("bad json", 0)
	end
	return DOCS[text]
end

local function use(run: ({ string }, Opts, (Result) -> ()) -> ())
	repo._set_host({ process = { run = run }, json = { decode = decode } })
end

-- Calls load_worktrees and returns how many times cb ran, then its arguments.
local function load_wt(cwd: string): (number, any, any, any)
	local n = 0
	local wts: any, r: any, err: any
	repo.load_worktrees(cwd, function(w, rp, e)
		n += 1
		wts, r, err = w, rp, e
	end)
	return n, wts, r, err
end

-- Calls load_prs and returns how many times cb ran, then its arguments.
local function load_pr(r: any): (number, any, any)
	local n = 0
	local prs: any, err: any
	repo.load_prs(r, function(p, e)
		n += 1
		prs, err = p, e
	end)
	return n, prs, err
end

local PR_ROOT = { root = "/r/main", name = "main", default_branch = "main" }

-- load_worktrees: success, wt warning on stderr still counts as success
do
	repo._reset_cache()
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "WT", stderr = "warning: stale hook" })
	end)
	local n, wts, r, err = load_wt("/r/feat")
	eq("wt ok: callback once", n, 1)
	eq("wt ok: no error", err, nil)
	eq("wt ok: repo root from main worktree", r and r.root, "/r/main")
	eq("wt ok: repo name", r and r.name, "main")
	eq("wt ok: worktree count", #wts, 2)
end

-- load_worktrees: non-zero exit joins stderr lines and drops wt's "▲" warnings
do
	use(function(_argv, _opts, cb)
		cb({ status = 128, stdout = "", stderr = "▲ User config has key forge\n✗ git failed\n  fatal: not a git repository" })
	end)
	local n, wts, r, err = load_wt("/tmp")
	eq("wt exit: callback once", n, 1)
	eq("wt exit: warnings dropped, lines joined", err, "✗ git failed fatal: not a git repository")
	eq("wt exit: no repo", r, nil)
	eq("wt exit: no worktrees", #wts, 0)
end

-- load_worktrees: wt before 0.85 rejects --minimal, so the call retries without it
do
	local calls: { { string } } = {}
	use(function(argv, _opts, cb)
		table.insert(calls, argv)
		if table.find(argv, "--minimal") then
			cb({ status = 2, stdout = "", stderr = "error: unexpected argument '--minimal' found\n\nUsage: wt list" })
		else
			cb({ status = 0, stdout = "WT", stderr = "" })
		end
	end)
	local n, wts, r, err = load_wt("/r")
	eq("old wt: callback once", n, 1)
	eq("old wt: no error", err, nil)
	eq("old wt: two runs", #calls, 2)
	eq("old wt: retry drops flag", table.find(calls[2], "--minimal"), nil)
	eq("old wt: worktrees parsed", #wts, 2)
	eq("old wt: repo found", r ~= nil, true)
end

-- load_worktrees: missing binary (runner raises)
do
	use(function(_argv, _opts, _cb)
		error("spawn wt: ENOENT", 0)
	end)
	local n, _, r, err = load_wt("/r")
	eq("wt missing: callback once", n, 1)
	eq("wt missing: error text", err, "worktrunk (wt) not found")
	eq("wt missing: no repo", r, nil)
end

-- load_worktrees: malformed JSON
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "MALFORMED" })
	end)
	local n, wts, r, err = load_wt("/r")
	eq("wt malformed: callback once", n, 1)
	check("wt malformed: error set", err ~= nil)
	eq("wt malformed: no repo", r, nil)
	eq("wt malformed: no worktrees", #wts, 0)
end

-- load_worktrees: decoded JSON without a main worktree
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "NOMAIN" })
	end)
	local n, _, r, err = load_wt("/r")
	eq("wt no main: callback once", n, 1)
	check("wt no main: error set", err ~= nil)
	eq("wt no main: no repo", r, nil)
end

-- load_worktrees: timeout
do
	use(function(_argv, _opts, cb)
		cb({ timed_out = true })
	end)
	local _, _, _, err = load_wt("/r")
	eq("wt timeout: error text", err, "worktrunk (wt) timed out")
end

-- load_worktrees: a second runner callback is ignored
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "WT" })
		cb({ status = 0, stdout = "WT" })
	end)
	local n = load_wt("/r")
	eq("wt double callback: fires once", n, 1)
end

-- load_worktrees: a raise after the callback surfaces, and cb does not run again
do
	local n = 0
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "WT" })
		error("boom", 0)
	end)
	local ok = pcall(repo.load_worktrees, "/r", function()
		n += 1
	end)
	eq("wt raise after callback: error surfaces", ok, false)
	eq("wt raise after callback: callback once", n, 1)
end

-- load_worktrees: wt runs from HOME so an untrusted mise.toml elsewhere cannot break the shim
do
	local wt_cwd: string? = "unset"
	repo._set_host({
		process = {
			run = function(_argv, opts, cb)
				wt_cwd = opts.cwd
				cb({ status = 1, stderr = "x" })
			end,
		},
		json = { decode = decode },
		getenv = function(name: string): string?
			return if name == "HOME" then "/home/x" else nil
		end,
	})
	load_wt("/r")
	eq("wt: runs from HOME", wt_cwd, "/home/x")
end

-- load_prs: success caches the list and runs in the repo root
do
	repo._reset_cache()
	local cwd: string? = nil
	use(function(_argv, opts, cb)
		cwd = opts.cwd
		cb({ status = 0, stdout = "PRS" })
	end)
	local n, prs, err = load_pr(PR_ROOT)
	eq("gh ok: callback once", n, 1)
	eq("gh ok: no error", err, nil)
	eq("gh ok: pr count", #prs, 1)
	eq("gh ok: runs in repo root", cwd, "/r/main")
	eq("gh ok: cache holds the list", repo.cached_prs("/r/main") == prs, true)
end

-- load_prs: failure leaves the earlier cached list in place
do
	repo._reset_cache()
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "PRS" })
	end)
	local _, first = load_pr(PR_ROOT)
	use(function(_argv, _opts, cb)
		cb({ status = 1, stdout = "", stderr = "gh: not logged in" })
	end)
	local n, prs, err = load_pr(PR_ROOT)
	eq("gh exit: callback once", n, 1)
	eq("gh exit: first stderr line", err, "gh: not logged in")
	eq("gh exit: empty list", #prs, 0)
	eq("gh exit: cache kept", repo.cached_prs("/r/main") == first, true)
end

-- load_prs: failure on a fresh root leaves the cache unset
do
	repo._reset_cache()
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "MALFORMED" })
	end)
	local _, _, err = load_pr(PR_ROOT)
	check("gh malformed: error set", err ~= nil)
	eq("gh malformed: cache not set", repo.cached_prs("/r/main"), nil)
end

-- load_prs: missing binary
do
	use(function(_argv, _opts, _cb)
		error("spawn gh: ENOENT", 0)
	end)
	local n, _, err = load_pr(PR_ROOT)
	eq("gh missing: callback once", n, 1)
	eq("gh missing: error text", err, "gh not found")
end

-- load_prs: a second runner callback is ignored
do
	repo._reset_cache()
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "PRS" })
		cb({ status = 0, stdout = "PRS" })
	end)
	local n = load_pr(PR_ROOT)
	eq("gh double callback: fires once", n, 1)
end

-- cached_prs: nil when unset, nil again after a reset
do
	repo._reset_cache()
	eq("cache: nil for a root never loaded", repo.cached_prs("/never/loaded"), nil)
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "PRS" })
	end)
	load_pr(PR_ROOT)
	repo._reset_cache()
	eq("cache: nil after reset", repo.cached_prs("/r/main"), nil)
end

-- open_url: false when the binary cannot start, true otherwise
do
	use(function(_argv, _opts, _cb)
		error("spawn open: ENOENT", 0)
	end)
	eq("open_url: false when the binary cannot start", repo.open_url("https://example.test"), false)
	use(function(_argv, _opts, _cb) end)
	eq("open_url: true when started", repo.open_url("https://example.test"), true)
end

if failures == 0 then
	print("ok")
else
	print("failures: " .. tostring(failures))
	error("repo tests failed")
end
