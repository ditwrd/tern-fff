--!strict
-- Run from repo root: mise exec -- luau tests/itemmodel_test.luau
-- The fake host answers `wt` and `gh` synchronously, so load runs to completion
-- inside each call and no binary is needed.

local itemmodel = require("../lib/itemmodel")
local repo = require("../lib/repo")
local wt = require("../lib/wt")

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

local function worktree(branch: string, path: string, main: boolean): any
	return {
		branch = branch,
		head = { subject = "work" },
		worktree = { path = path, main = main, current = false, previous = false, detached = false },
	}
end

-- Decoded documents, keyed by the stdout text the fake runner returns.
local DOCS: { [string]: any } = {
	WT = {
		repo = { default_branch = "main", forge = { name = "github" } },
		items = { worktree("main", "/r/main", true), worktree("feat", "/r/feat", false) },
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

-- Enough worktrees to pass the 200-row cap.
local big_items: { any } = { worktree("main", "/r/main", true) }
for i = 1, 250 do
	table.insert(big_items, worktree("b" .. i, "/r/b" .. i, false))
end
DOCS.WTBIG = { repo = { default_branch = "main", forge = { name = "github" } }, items = big_items }

local function decode(text: string): any
	return DOCS[text]
end

-- Runs made to the fake runner since the last reset.
local runs = 0

-- `wt_out` nil means the wt binary cannot start, which the runner reports by raising.
local function fake(wt_out: Result?, gh_out: Result)
	repo._set_host({
		process = {
			run = function(argv: { string }, _opts: Opts, cb: (Result) -> ())
				runs += 1
				if argv[1] == "wt" then
					local out = wt_out
					if out == nil then
						error("spawn wt: ENOENT", 0)
					end
					cb(out)
				else
					cb(gh_out)
				end
			end,
		},
		json = { decode = decode },
	})
end

local function reset()
	repo._reset_cache()
	runs = 0
end

local WT_OK: Result = { status = 0, stdout = "WT" }
local PRS_OK: Result = { status = 0, stdout = "PRS" }

-- load: success fills worktrees, PRs and repo; the view is notified; a second load is a no-op
do
	reset()
	fake(WT_OK, PRS_OK)
	local st = itemmodel.new()
	local changes = 0
	itemmodel.load(st, "/r/feat", function()
		changes += 1
	end)
	eq("load ok: loaded", st.loaded, true)
	eq("load ok: not loading", st.loading, false)
	eq("load ok: repo root from main worktree", st.repo and st.repo.root, "/r/main")
	eq("load ok: worktree count", #st.wts, 2)
	eq("load ok: pr count", #st.prs, 1)
	eq("load ok: no load error", st.load_error, nil)
	eq("load ok: no gh error", st.gh_error, nil)
	check("load ok: notified after worktrees and PRs", changes >= 2, "changes " .. tostring(changes))
	local before = runs
	itemmodel.load(st, "/r/feat", function() end)
	eq("load ok: second load runs nothing", runs, before)
end

-- load: wt errors become load_error text
do
	reset()
	fake({ status = 128, stdout = "", stderr = "fatal: not a git repository\nmore" }, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/tmp", function() end)
	eq("load not a repo: text", st.load_error, "not a git repo")
	eq("load not a repo: no worktrees", #st.wts, 0)
	eq("load not a repo: loaded", st.loaded, true)
	eq("load not a repo: not loading", st.loading, false)
end

do
	reset()
	fake({ status = 2, stdout = "", stderr = "wt: unknown flag\n" }, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)
	eq("load wt error: first stderr line", st.load_error, "wt: unknown flag")
	eq("load wt error: gh not run", runs, 1)
end

do
	reset()
	fake(nil, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)
	eq("load wt missing: text", st.load_error, "worktrunk (wt) not found")
end

-- load: no cwd means no repo, and wt is never started
do
	reset()
	fake(WT_OK, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "", function() end)
	eq("load empty cwd: not a git repo", st.load_error, "not a git repo")
	eq("load empty cwd: loaded", st.loaded, true)
	eq("load empty cwd: no process run", runs, 0)

	local nil_st = itemmodel.new()
	itemmodel.load(nil_st, nil, function() end)
	eq("load nil cwd: not a git repo", nil_st.load_error, "not a git repo")
	eq("load nil cwd: no process run", runs, 0)
end

-- load: gh failure keeps the worktrees and records gh_error
do
	reset()
	fake(WT_OK, { status = 1, stdout = "", stderr = "HTTP 401: bad credentials" })
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)
	eq("gh fail: gh error", st.gh_error, "HTTP 401: bad credentials")
	eq("gh fail: no load error", st.load_error, nil)
	eq("gh fail: worktrees still listed", #st.wts, 2)
	eq("gh fail: no prs", #st.prs, 0)
	eq("gh fail: not loading", st.loading, false)
end

-- items: filtering per mode, and ':' in worktrees mode returns nothing
do
	reset()
	fake(WT_OK, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)
	eq("items worktrees: empty query keeps all", #itemmodel.items(st, "worktrees", ""), 2)
	local feat = itemmodel.items(st, "worktrees", "feat")
	eq("items worktrees: query narrows", #feat, 1)
	eq("items worktrees: matched branch", feat[1] and feat[1].branch, "feat")
	eq("items worktrees: no match", #itemmodel.items(st, "worktrees", "zzqx"), 0)
	eq("items worktrees: colon returns none", #itemmodel.items(st, "worktrees", ":list"), 0)
	eq("items prs: one open PR", #itemmodel.items(st, "prs", ""), 1)
	eq("items prs: title match", #itemmodel.items(st, "prs", "login"), 1)
	eq("items prs: no match", #itemmodel.items(st, "prs", "zzqx"), 0)
end

-- items: "#" in worktrees mode searches PRs by number, title, branch or author
do
	reset()
	fake(WT_OK, PRS_OK)
	local loaded = itemmodel.new()
	itemmodel.load(loaded, "/r/feat", function() end)
	eq("pr search: bare # lists every PR", #itemmodel.items(loaded, "worktrees", "#"), 1)
	eq("pr search: number", #itemmodel.items(loaded, "worktrees", "#12"), 1)
	eq("pr search: wrong number", #itemmodel.items(loaded, "worktrees", "#99"), 0)
	eq("pr search: title word", #itemmodel.items(loaded, "worktrees", "#login"), 1)
	eq("pr search: author", #itemmodel.items(loaded, "worktrees", "# ana"), 1)
	local hit = itemmodel.items(loaded, "worktrees", "#12")[1]
	eq("pr search: row is a PR", hit and hit.kind, "pr")
	eq("pr search: PR with a worktree keeps its path", hit and hit.path, "/r/feat")
	eq("pr search: no match", #itemmodel.items(loaded, "worktrees", "#zzqx"), 0)
	eq("pr search: no # means worktrees", #itemmodel.items(loaded, "worktrees", ""), 2)
	eq("pr search: bar text", itemmodel.view(loaded, "worktrees", "#12", 1).bar_text, "Pull requests: ↵ switches to the selected one")
	eq("pr search: no create hint", itemmodel.view(loaded, "worktrees", "#login", 1).bar_text:find("ctrl+n", 1, true), nil)
end

-- view: selection clamps, rows are capped, placeholders per mode
do
	reset()
	fake(WT_OK, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)

	local v = itemmodel.view(st, "worktrees", "", 99)
	eq("view: total", v.total, 2)
	eq("view: shown", v.shown, 2)
	eq("view: rows built", #v.rows, 2)
	eq("view: selected clamped to last row", v.selected, 2)
	eq("view: selected clamped to first row", itemmodel.view(st, "worktrees", "", 0).selected, 1)
	eq("view: no matches selected stays 1", itemmodel.view(st, "worktrees", "zzqx", 5).selected, 1)
	eq("view: no matches shown", itemmodel.view(st, "worktrees", "zzqx", 5).shown, 0)
	eq("view: worktrees placeholder", v.placeholder, "worktrunk branch, #pr, or :command")
	eq("view: prs placeholder", itemmodel.view(st, "prs", "", 1).placeholder, "pull request title, #number, branch")
	eq("view: worktrees hint count", #v.hints, 8)
	eq("view: prs hint count", #itemmodel.view(st, "prs", "", 1).hints, 7)
end

do
	reset()
	fake({ status = 0, stdout = "WTBIG" }, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)
	local v = itemmodel.view(st, "worktrees", "", 500)
	eq("view cap: total counts every match", v.total, 251)
	eq("view cap: shown stops at 200", v.shown, 200)
	eq("view cap: rows stop at 200", #v.rows, 200)
	eq("view cap: selected clamped to shown", v.selected, 200)
end

-- view: empty text per state
do
	reset()
	local st = itemmodel.new()
	st.loading = true
	eq("empty: loading worktrunk", itemmodel.view(st, "worktrees", "", 1).empty, "Loading worktrunk...")
	eq("empty: loading pull requests", itemmodel.view(st, "prs", "", 1).empty, "Loading pull requests...")
	st.loading = false
	st.load_error = "not a git repo"
	eq("empty: load error shown", itemmodel.view(st, "worktrees", "", 1).empty, "not a git repo")
	eq("empty: load error shown in prs", itemmodel.view(st, "prs", "", 1).empty, "not a git repo")
	st.load_error = nil
	st.gh_error = "HTTP 401: bad credentials"
	eq("empty: gh error in prs mode", itemmodel.view(st, "prs", "", 1).empty, "gh: HTTP 401: bad credentials")
	st.gh_error = nil
	eq("empty: no matches", itemmodel.view(st, "worktrees", "zzqx", 1).empty, "No matches")
end

-- view: bar text and kind
do
	reset()
	fake(WT_OK, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)

	local confirm: wt.Item = {
		id = "w:feat",
		kind = "worktree",
		branch = "feat",
		path = "/r/feat",
		main = false,
		current = true,
	}
	st.confirm = confirm
	local c = itemmodel.view(st, "worktrees", "", 1)
	eq("bar confirm: text", c.bar_text, "Remove feat?  ↵ yes, any other key cancels")
	eq("bar confirm: kind", c.bar_kind, "confirm")
	st.confirm = nil

	local create = itemmodel.view(st, "worktrees", "new thing", 1)
	eq("bar create: text", create.bar_text, "ctrl+n create: new-thing")
	eq("bar create: kind", create.bar_kind, "info")
	local invalid = itemmodel.view(st, "worktrees", "~^", 1)
	eq("bar create: invalid name", invalid.bar_text, "ctrl+n create: invalid name")

	local run = itemmodel.view(st, "worktrees", ":list", 1)
	eq("bar run: text", run.bar_text, "↵ run: wt list")
	eq("bar run: kind", run.bar_kind, "info")
	local bare = itemmodel.view(st, "worktrees", ":", 1)
	eq("bar run: bare colon asks for a command", bare.bar_text, "Type a worktrunk command after :")

	eq("bar: empty query hidden", itemmodel.view(st, "worktrees", "", 1).bar_text, "")
	eq("bar: empty query kind", itemmodel.view(st, "worktrees", "", 1).bar_kind, "")
	eq("bar: no create hint in prs mode", itemmodel.view(st, "prs", "new thing", 1).bar_text, "")
end

-- selected_item: the row under the selection, nil with no rows
do
	reset()
	fake(WT_OK, PRS_OK)
	local st = itemmodel.new()
	itemmodel.load(st, "/r/feat", function() end)
	local first = itemmodel.selected_item(st, "worktrees", "", 1)
	eq("selected item: first row", first and first.branch, "main")
	local last = itemmodel.selected_item(st, "worktrees", "", 9)
	eq("selected item: clamped past end", last and last.branch, "feat")
	eq("selected item: none without rows", itemmodel.selected_item(st, "worktrees", "zzqx", 1), nil)
end

local function jira(key: string, summary: string, issue_type: string): any
	return {
		key = key,
		summary = summary,
		status = "To Do",
		status_category = "new",
		type = issue_type,
		project = string.match(key, "^(%a+)") or "",
		updated = "2026-12-01T00:00:00Z",
		url = "https://example.test/browse/" .. key,
	}
end

local function has_hint(hints: { { keys: string, label: string } }, keys: string): boolean
	for _, hint in hints do
		if hint.keys == keys then
			return true
		end
	end
	return false
end

-- jira_query: "/" searches, a bare KEY-123 looks one up, anything else filters locally
do
	local kind, text = itemmodel.jira_query("/dark mode")
	eq("jira query search: kind", kind, "search")
	eq("jira query search: text", text, "dark mode")
	kind, text = itemmodel.jira_query(" plat-12 ")
	eq("jira query key: kind", kind, "key")
	eq("jira query key: uppercased", text, "PLAT-12")
	kind, text = itemmodel.jira_query("plat")
	eq("jira query plain word: local", kind, "local")
	eq("jira query plain word: text", text, "plat")
	kind, text = itemmodel.jira_query("/ x ")
	eq("jira query search: trimmed", text, "x")
end

-- view jira: issue rows, bar, hints, selection
do
	local st = itemmodel.new()
	st.jira_status = "ready"
	st.jira_issues = { jira("PLAT-1", "Crash on save", "Bug"), jira("PLAT-2", "Add login", "Story") }
	local v = itemmodel.view(st, "jira", "", 9)
	eq("jira view: rows", #v.rows, 2)
	eq("jira view: total", v.total, 2)
	eq("jira view: shown", v.shown, 2)
	eq("jira view: selection clamped", v.selected, 2)
	eq("jira view: bug row kind", v.rows[1] and v.rows[1].kind, "jira-bug")
	eq("jira view: placeholder", v.placeholder, "Jira issue, /search text, or KEY-123")
	check("jira view: ctrl+y in hints", has_hint(v.hints, "ctrl+y"))
	local picked = itemmodel.selected_issue(st, "", 2)
	eq("jira view: selected issue", picked and picked.key, "PLAT-2")
	eq("jira view: no worktree items", #itemmodel.items(st, "jira", ""), 0)
	eq("jira view: no selected worktree item", itemmodel.selected_item(st, "jira", "", 1), nil)
	local first = itemmodel.view(st, "jira", "", 1)
	eq("jira view: bar create text", first.bar_text, "↵ create fix/PLAT-1-crash-on-save")
	eq("jira view: bar kind", first.bar_kind, "info")
end

-- view jira: each state replaces the rows with one state row
do
	local st = itemmodel.new()
	st.jira_status = "loading"
	local loading = itemmodel.view(st, "jira", "", 1)
	eq("jira loading: one row", #loading.rows, 1)
	eq("jira loading: state row kind", loading.rows[1] and loading.rows[1].kind, "jira-state")
	eq("jira loading: counts show no issues", loading.total, 0)
	eq("jira loading: text", loading.rows[1] and loading.rows[1].segs[1].text, "Loading Jira issues...")
	eq("jira loading: no selected issue", itemmodel.selected_issue(st, "", 1), nil)
	eq("jira loading: no bar", loading.bar_text, "")

	st.jira_status = "logged_out"
	local out = itemmodel.view(st, "jira", "", 1)
	eq("jira logged out: text", out.rows[1] and out.rows[1].segs[1].text, "Not logged in. Press Enter to run twg login")
	eq("jira logged out: no selected issue", itemmodel.selected_issue(st, "", 1), nil)

	st.jira_status = "error"
	st.jira_error = "HTTP 500"
	local failed = itemmodel.view(st, "jira", "", 1)
	eq("jira error: message shown", failed.rows[1] and failed.rows[1].segs[1].text, "HTTP 500")
end

-- view jira: "/text" shows the server result only for that text
do
	local st = itemmodel.new()
	st.jira_status = "ready"
	st.jira_search = { query = "dark mode", issues = { jira("PLAT-7", "Dark mode toggle", "Story") }, loading = false }
	local hit = itemmodel.view(st, "jira", "/dark mode", 1)
	eq("jira search: result shown", hit.total, 1)
	local picked = itemmodel.selected_issue(st, "/dark mode", 1)
	eq("jira search: result key", picked and picked.key, "PLAT-7")

	local stale = itemmodel.view(st, "jira", "/other", 1)
	eq("jira search stale: loading row", stale.rows[1] and stale.rows[1].segs[1].text, "Loading Jira issues...")

	st.jira_search = { query = "dark mode", issues = {}, loading = false, error = "HTTP 500" }
	local failed = itemmodel.view(st, "jira", "/dark mode", 1)
	eq("jira search error: kind", failed.rows[1] and failed.rows[1].kind, "jira-state")
	eq("jira search error: message", failed.rows[1] and failed.rows[1].segs[1].text, "HTTP 500")
end

-- view jira: a KEY-123 query shows the cached issue, else the server result for that key
do
	local st = itemmodel.new()
	st.jira_status = "ready"
	st.jira_issues = { jira("PLAT-1", "Crash on save", "Bug") }
	st.jira_search = { query = "PLAT-9", issues = { jira("PLAT-9", "Old thing", "Task") }, loading = false }
	local cached = itemmodel.selected_issue(st, "plat-1", 1)
	eq("jira key: cached issue", cached and cached.key, "PLAT-1")
	local remote = itemmodel.selected_issue(st, " plat-9 ", 1)
	eq("jira key: server result", remote and remote.key, "PLAT-9")
	eq("jira key: unknown key has no rows", #itemmodel.jira_issues(st, "PLAT-5"), 0)
end

-- jira_branch: an existing worktree wins; else the type comes from the override or the issue
do
	local st = itemmodel.new()
	local story = jira("PLAT-2", "Add login", "Story")
	local name, exists = itemmodel.jira_branch(st, story)
	eq("jira branch new: name", name, "feat/PLAT-2-add-login")
	eq("jira branch new: no worktree", exists, false)
	st.jira_types["PLAT-2"] = "hotfix"
	name, exists = itemmodel.jira_branch(st, story)
	eq("jira branch override: prefix", name, "hotfix/PLAT-2-add-login")
	st.jira_types = {}
	st.wts = { worktree("feat/PLAT-1-x", "/r/x", false) }
	name, exists = itemmodel.jira_branch(st, jira("PLAT-1", "Crash on save", "Bug"))
	eq("jira branch existing: name", name, "feat/PLAT-1-x")
	eq("jira branch existing: exists", exists, true)
	st.jira_issues = { jira("PLAT-1", "Crash on save", "Bug") }
	st.jira_status = "ready"
	local v = itemmodel.view(st, "jira", "", 1)
	eq("jira bar existing: switch text", v.bar_text, "↵ switch to feat/PLAT-1-x")
end

-- hints: ctrl+j opens Jira from worktrees and PRs
do
	local st = itemmodel.new()
	check("hints: worktrees has ctrl+j", has_hint(itemmodel.view(st, "worktrees", "", 1).hints, "ctrl+j"))
	check("hints: prs has ctrl+j", has_hint(itemmodel.view(st, "prs", "", 1).hints, "ctrl+j"))
end
-- count: jira counts issue rows, other modes count items
do
	local st = itemmodel.new()
	st.jira_issues = {
		{ key = "A-1", summary = "x", status = "To Do", status_category = "new", type = "Task", project = "A", updated = "", url = "" },
	}
	check("count: jira issues", itemmodel.count(st, "jira", "") == 1)
	check("count: jira state row is not selectable", itemmodel.count(itemmodel.new(), "jira", "") == 0)
	check("count: prs empty", itemmodel.count(st, "prs", "") == 0)
end

if failures == 0 then
	print("ok")
else
	print("failures: " .. tostring(failures))
	error("itemmodel tests failed")
end
