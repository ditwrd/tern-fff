--!strict
-- Run from the repo root: mise exec -- luau tests/itemview_test.luau

local itemview = require("../lib/itemview")
local wt = require("../lib/wt")
local issue = require("../lib/issue")

local function eq(got: string, want: string, what: string)
	if got ~= want then
		error(string.format("FAIL: %s\n  got:  %q\n  want: %q", what, got, want), 2)
	end
end

local function wtree(branch: string, path: string, main: boolean?, current: boolean?): wt.Item
	return {
		id = "w:" .. branch,
		kind = "worktree",
		branch = branch,
		path = path,
		pr = nil,
		main = main == true,
		current = current == true,
	}
end

local function pr(number: number, branch: string, title: string, draft: boolean, path: string?): wt.Item
	local p: wt.Pr = {
		number = number,
		title = title,
		branch = branch,
		author = "ana",
		draft = draft,
		url = "https://github.com/acme/repo/pull/" .. tostring(number),
		cross_repo = false,
	}
	return {
		id = "pr:" .. tostring(number),
		kind = "pr",
		branch = branch,
		path = path,
		pr = p,
		main = false,
		current = false,
	}
end

local function ids(items: { wt.Item }): string
	local out: { string } = {}
	for _, item in items do
		table.insert(out, item.id)
	end
	return table.concat(out, ",")
end

-- Hit spans in brackets, so a highlight reads as "feat/[log]in".
local function render(segs: { itemview.Seg }): string
	local out: { string } = {}
	for _, s in segs do
		table.insert(out, if s.hit then "[" .. s.text .. "]" else s.text)
	end
	return table.concat(out)
end

-- Every word must match the same item.
do
	local items = { wtree("feat/login", "/r/feat-login"), wtree("feat/billing", "/r/feat-billing") }
	eq(ids(itemview.rank(items, "feat log")), "w:feat/login", "AND of words keeps only items matching every word")
end

-- Higher summed score wins even when it comes later in the input.
do
	-- "api" scores 11 on "zzapizz" (contiguous run after a gap) and 19 on "a-p-i" (word starts).
	local items = { wtree("zzapizz", "/r/x"), wtree("a-p-i", "/r/y") }
	eq(ids(itemview.rank(items, "api")), "w:a-p-i,w:zzapizz", "higher summed score ranks first")
end

-- Equal scores keep input order.
do
	local items = { wtree("api-y", "/r/y"), wtree("api-x", "/r/x") }
	eq(ids(itemview.rank(items, "api")), "w:api-y,w:api-x", "equal scores keep input order")
end

-- A blank query returns the list in input order.
do
	local items = { wtree("b", "/r/b"), wtree("a", "/r/a") }
	eq(ids(itemview.rank(items, "")), "w:b,w:a", "empty query keeps input order")
	eq(ids(itemview.rank(items, "   ")), "w:b,w:a", "blank query keeps input order")
end

-- "#12" finds PR 12 by its number token.
do
	local items = {
		wtree("main", "/r/repo", true),
		pr(7, "feat/b", "Other", false, nil),
		pr(12, "feat/a", "Fix login", false, nil),
	}
	eq(ids(itemview.rank(items, "#12")), "pr:12", "#12 finds PR 12 only")
end

-- PR row: chip is the number, kind is the PR tone, secondary is the title.
do
	local r = itemview.row(pr(12, "feat/a", "Fix login", false, "/r/feat-a"), "", 3)
	eq(r.key, "3", "row key is the index")
	eq(r.chip, "#12", "PR chip")
	eq(r.kind, "pr", "PR kind")
	eq(r.secondary, "Fix login", "PR secondary is the title")
	eq(r.status, "", "ready PR has no status")
	eq(render(r.segs), "feat/a", "empty query leaves the branch plain")
end

-- Draft PR: its own tone and a draft status.
do
	local r = itemview.row(pr(9, "wip", "Draft", true, nil), "", 1)
	eq(r.kind, "pr-draft", "draft PR kind")
	eq(r.status, "draft", "draft PR status")
end

-- Main worktree: "main" chip and tone, directory name as secondary.
do
	local r = itemview.row(wtree("main", "/r/repo", true), "", 1)
	eq(r.chip, "main", "main chip")
	eq(r.kind, "main", "main kind")
	eq(r.secondary, "repo", "main secondary is the directory name")
end

-- Plain worktree: "wt" chip and tone, current flag carried over.
do
	local r = itemview.row(wtree("feat/x", "/r/wt-x", false, true), "", 2)
	eq(r.chip, "wt", "worktree chip")
	eq(r.kind, "wt", "worktree kind")
	eq(r.secondary, "wt-x", "worktree secondary is the directory name")
	if not r.current then
		error("FAIL: current worktree row lost its current flag", 2)
	end
end

-- Detached worktree: no branch, so the directory name is the label.
do
	local r = itemview.row(wtree("", "/r/detached-1"), "", 4)
	eq(render(r.segs), "detached-1", "detached row labelled by directory name")
end

-- Highlights mark the matched span only.
do
	local r = itemview.row(wtree("feat/login", "/r/feat-login"), "log", 1)
	eq(render(r.segs), "feat/[log]in", "highlight marks the matched span")
end

-- Several words each mark their own span; unmatched text between them stays plain.
do
	local r = itemview.row(wtree("feat/login", "/r/feat-login"), "feat log", 1)
	eq(render(r.segs), "[feat]/[log]in", "word matches mark separate spans")
end

-- A hit on a non-ASCII byte leaves the whole branch plain.
do
	local r = itemview.row(wtree("café/x", "/r/cafe"), "é", 1)
	eq(render(r.segs), "café/x", "match on non-ASCII bytes leaves the branch plain")
end

-- An ASCII match in a non-ASCII branch keeps characters whole.
do
	local r = itemview.row(wtree("café/x", "/r/cafe"), "caf", 1)
	eq(render(r.segs), "[caf]é/x", "ASCII match in a non-ASCII branch keeps characters whole")
end

local function jira(key: string, typ: string, summary: string, status: string, priority: string?, category: string): issue.Issue
	return {
		key = key,
		summary = summary,
		status = status,
		status_category = category,
		type = typ,
		priority = priority,
		project = "PLAT",
		updated = "2026-01-01T00:00:00.000+0000",
		url = "https://example.atlassian.net/browse/" .. key,
	}
end

local function keys(list: { issue.Issue }): string
	local out: { string } = {}
	for _, it in list do
		table.insert(out, it.key)
	end
	return table.concat(out, ",")
end

local issues: { issue.Issue } = {
	jira("PLAT-1", "Bug", "Login redirect broken", "In Progress", "High", "indeterminate"),
	jira("PLAT-2", "Story", "Add dark mode", "To Do", nil, "new"),
	jira("PLAT-3", "Task", "Update docs", "Done", nil, "done"),
}

-- An empty query returns the input table itself.
do
	if itemview.rank_issues(issues, "") ~= issues then
		error("FAIL: empty query returns the input table", 2)
	end
end

-- Each word must match; only the matching issue survives.
do
	eq(keys(itemview.rank_issues(issues, "dark")), "PLAT-2", "dark matches only PLAT-2")
	eq(keys(itemview.rank_issues(issues, "plat-3 docs")), "PLAT-3", "plat-3 docs matches only PLAT-3")
	eq(keys(itemview.rank_issues(issues, "zzzz")), "", "no match returns an empty list")
end

-- A Bug row uses the bug tone; status is secondary and priority is detail.
do
	local r = itemview.jira_row(issues[1], "", 1)
	eq(r.chip, "bug", "Bug chip is the lowercase type")
	eq(r.kind, "jira-bug", "Bug kind")
	eq(r.secondary, "In Progress", "status is the secondary text")
	eq(r.detail, "High", "priority is the detail")
	eq(r.key, "1", "jira row key is the index")
	eq(render(r.segs), "PLAT-1 Login redirect broken", "label is key and summary")
end

-- A non-bug row uses the plain jira tone; a missing priority is an empty detail.
do
	local r = itemview.jira_row(issues[2], "", 2)
	eq(r.kind, "jira", "non-bug kind")
	eq(r.detail, "", "missing priority is an empty detail")
end

-- A query word marks its span in the label.
do
	local r = itemview.jira_row(issues[2], "dark", 2)
	local hit = false
	for _, s in r.segs do
		if s.hit then
			hit = true
		end
	end
	if not hit then
		error("FAIL: query word marks a span in the jira label", 2)
	end
end

-- A state row shows its fixed text and the index as key.
do
	local r = itemview.state_row("logged_out", nil, 4)
	eq(render(r.segs), itemview.STATE_TEXT.logged_out, "logged-out row shows fixed text")
	eq(r.key, "4", "state row key is the index")
end

-- An error keeps the command's message when there is one.
do
	eq(render(itemview.state_row("error", "boom", 1).segs), "boom", "error keeps the command message")
	eq(render(itemview.state_row("error", nil, 1).segs), itemview.STATE_TEXT.error, "error without message uses fixed text")
end

-- Jira and state rows are never header or tab rows.
do
	local rows: { itemview.ItemRow } = {
		itemview.jira_row(issues[1], "", 1),
		itemview.jira_row(issues[2], "", 2),
		itemview.state_row("loading", nil, 3),
	}
	for _, r in rows do
		if r.header or r.tab then
			error("FAIL: jira or state row set header or tab", 2)
		end
	end
end

print("ok")
