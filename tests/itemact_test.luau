--!strict
-- Run from repo root: mise exec -- luau tests/itemact_test.luau

local itemact = require("../lib/itemact")
local model = require("../lib/model")
local repo = require("../lib/repo")
local wt = require("../lib/wt")
local itemmodel = require("../lib/itemmodel")
local issue = require("../lib/issue")
local itemview = require("../lib/itemview")
type State = itemmodel.State

local function eq(got: any, want: any, what: string)
	if got ~= want then
		error(string.format("FAIL: %s\n got: %s\n want: %s", what, tostring(got), tostring(want)), 2)
	end
end

local REPO: wt.Repo = { root = "/r/repo", name = "repo", default_branch = "main" }
local MAIN: wt.Worktree = {
	branch = "main",
	path = "/r/repo",
	main = true,
	current = false,
	previous = false,
	detached = false,
	subject = "",
}
local FEAT: wt.Worktree = {
	branch = "feat",
	path = "/r/feat",
	main = false,
	current = false,
	previous = false,
	detached = false,
	subject = "",
}
local PR: wt.Pr = {
	number = 12,
	title = "Fix login",
	branch = "fix-login",
	author = "ada",
	draft = false,
	url = "https://github.com/o/r/pull/12",
	cross_repo = false,
}

-- Hand-built State, per the contract's fields, so the test does not depend on
-- itemmodel.new.
local function new_state(wts: { wt.Worktree }, prs: { wt.Pr }): State
	return {
		repo = REPO,
		wts = wts,
		prs = prs,
		loading = false,
		loaded = true,
		load_error = nil,
		confirm = nil,
		jira_issues = {},
		jira_status = "idle",
		jira_types = {},
	}
end

local function pane(id: number, cwd: string): model.Entry
	return {
		kind = "pane",
		id = "p:" .. id,
		pane = id,
		session = 1,
		session_name = "Work",
		tab = 1,
		position = 1,
		tab_title = "Shell",
		cwd = cwd,
		program = "zsh",
		title = "",
		focused = false,
		busy = false,
		at_prompt = true,
		command = "",
		index = id,
	}
end

type Record = {
	runs: { { pane: number, text: string } },
	toasts: { { level: string, text: string } },
	created: { { name: string, cwd: string } },
}

-- Fake cx. `focused` is the pane cx.session:focused() reports.
local function fake_cx(focused: number): (any, Record)
	local rec: Record = { runs = {}, toasts = {}, created = {} }
	local cx: any = {}
	function cx:run(id: number, text: string)
		table.insert(rec.runs, { pane = id, text = text })
	end
	function cx:toast(level: string, text: string)
		table.insert(rec.toasts, { level = level, text = text })
	end
	cx.sessions = {}
	function cx.sessions:create(opts: { name: string, cwd: string })
		table.insert(rec.created, { name = opts.name, cwd = opts.cwd })
	end
	cx.session = {}
	function cx.session:focused(): number
		return focused
	end
	return cx, rec
end

-- Records every process run, so browser tests see the argv `open` would get.
local opened: { { string } } = {}
repo._set_host({
	process = {
		run = function(argv: { string }, _opts: any, _done: any)
			table.insert(opened, argv)
		end,
	},
	json = {
		decode = function(_text: string): any
			return nil
		end,
	},
})

-- activate: selected worktree is switched in the origin pane
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "worktrees", "", 2, pane(7, "/r/repo"), {}, false)
	eq(ok, true, "activate worktree returns true")
	eq(#rec.runs, 1, "activate types one command")
	eq(rec.runs[1].pane, 7, "activate types into the origin pane")
	eq(rec.runs[1].text, "wt switch feat\r", "activate switches the selected worktree")
end

-- activate: selection indexes the filtered list, not the raw worktree list
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	itemact.activate(cx, st, "worktrees", "feat", 1, pane(7, "/r/repo"), {}, false)
	eq(rec.runs[1].text, "wt switch feat\r", "activate follows the filtered list")
end

-- activate: new space variant creates the session and types into its pane
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "worktrees", "", 2, pane(7, "/r/repo"), {}, true)
	eq(ok, true, "activate in new space returns true")
	eq(rec.created[1].name, "repo · feat", "new space is named after the branch")
	eq(rec.created[1].cwd, "/r/repo", "new space opens at the repo root")
	eq(rec.runs[1].pane, 42, "command runs in the new space's pane")
	eq(#rec.toasts, 0, "no toast on a clean new space")
end

-- activate: a PR without a worktree switches with its number
do
	local st = new_state({}, { PR })
	local cx, rec = fake_cx(42)
	itemact.activate(cx, st, "prs", "", 1, pane(7, "/r/repo"), {}, false)
	eq(rec.runs[1].text, "wt switch pr:12\r", "activate a PR without a worktree uses pr:<n>")
end

-- activate: colon query runs the rest as a wt command in the origin pane
do
	local st = new_state({ MAIN }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "worktrees", ":list --json", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, true, "colon command returns true")
	eq(rec.runs[1].text, "wt list --json\r", "colon command types wt with the rest")
end

-- activate: a bare colon is refused with an info toast
do
	local st = new_state({ MAIN }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "worktrees", ":  ", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, false, "empty colon command returns false")
	eq(rec.toasts[1].level, "info", "empty colon command toasts info")
	eq(rec.toasts[1].text, "Type a worktrunk command after :", "empty colon command toast text")
	eq(#rec.runs, 0, "empty colon command types nothing")
end

-- create: invalid name is refused with a warning, nothing runs
do
	local st = new_state({ MAIN }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.create(cx, st, "~^:", pane(7, "/r/repo"), {}, false)
	eq(ok, false, "invalid create returns false")
	eq(rec.toasts[1].level, "warning", "invalid create toasts a warning")
	eq(rec.toasts[1].text, "Type a valid branch name first", "invalid create toast text")
	eq(#rec.runs, 0, "invalid create types nothing")
	eq(#rec.created, 0, "invalid create opens no space")
end

-- create: valid name is normalised and typed as `wt switch -c`
do
	local st = new_state({ MAIN }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.create(cx, st, "feat new", pane(7, "/r/repo"), {}, false)
	eq(ok, true, "valid create returns true")
	eq(rec.runs[1].pane, 7, "create types into the origin pane")
	eq(rec.runs[1].text, "wt switch -c feat-new\r", "create normalises the name and creates the branch")
end

-- create: new space variant names the space after the new branch
do
	local st = new_state({ MAIN }, {})
	local cx, rec = fake_cx(42)
	itemact.create(cx, st, "feat new", pane(7, "/r/repo"), {}, true)
	eq(rec.created[1].name, "repo · feat-new", "create in new space names it after the branch")
	eq(rec.runs[1].text, "wt switch -c feat-new\r", "create in new space types the command")
end

-- create: a # search is not a branch name
do
	local st = new_state({ MAIN }, { PR })
	local cx, rec = fake_cx(42)
	local ok = itemact.create(cx, st, "#login", pane(7, "/r/repo"), {}, false)
	eq(ok, false, "create under a # search returns false")
	eq(rec.toasts[1].text, "Clear the # search to name a branch", "create under a # search toast text")
	eq(#rec.runs, 0, "create under a # search types nothing")
end

-- begin_remove: a PR row without a worktree has nothing to remove
do
	local st = new_state({ MAIN }, { PR })
	local cx, rec = fake_cx(42)
	local ok = itemact.begin_remove(cx, st, "worktrees", "#12", 1)
	eq(ok, false, "removing a PR row with no worktree returns false")
	eq(rec.toasts[1].text, "No worktree to remove", "no-worktree refusal toast text")
	eq(st.confirm, nil, "PR row with no worktree is not armed")
end

-- activate: Enter on a # search result for a PR without a worktree types `wt switch pr:N`
do
	local st = new_state({ MAIN }, { PR })
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "worktrees", "#12", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, true, "activate on a # search result returns true")
	eq(rec.runs[1].text, "wt switch pr:12\r", "activate on a # search result switches to the PR")
end

-- begin_remove: the main worktree is refused with a warning, nothing is armed
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.begin_remove(cx, st, "worktrees", "", 1)
	eq(ok, false, "removing the main worktree returns false")
	eq(rec.toasts[1].level, "warning", "main worktree refusal toasts a warning")
	eq(rec.toasts[1].text, "Cannot remove the main worktree", "main worktree refusal toast text")
	eq(st.confirm, nil, "main worktree is not armed for removal")
end

-- begin_remove: a linked worktree is armed, not removed yet
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	local ok = itemact.begin_remove(cx, st, "worktrees", "", 2)
	eq(ok, true, "begin_remove on a worktree returns true")
	eq(st.confirm ~= nil and st.confirm.branch, "feat", "begin_remove arms the selected worktree")
	eq(#rec.runs, 0, "begin_remove types nothing")
end

-- begin_remove: only worktrees mode removes
do
	local st = new_state({ MAIN, FEAT }, { PR })
	local cx = fake_cx(42)
	eq(itemact.begin_remove(cx, st, "prs", "", 1), false, "begin_remove in prs mode returns false")
	eq(st.confirm, nil, "begin_remove in prs mode arms nothing")
end

-- confirm_remove: clears the confirm bar and removes in the origin pane
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	itemact.begin_remove(cx, st, "worktrees", "", 2)
	local ok = itemact.confirm_remove(cx, st, pane(7, "/r/repo"), {})
	eq(ok, true, "confirm_remove returns true")
	eq(st.confirm, nil, "confirm_remove clears st.confirm")
	eq(rec.runs[1].pane, 7, "confirm_remove types into the origin pane")
	eq(rec.runs[1].text, "wt remove feat\r", "confirm_remove types wt remove")
end

-- confirm_remove: with nothing armed it does nothing
do
	local st = new_state({ MAIN, FEAT }, {})
	local cx, rec = fake_cx(42)
	eq(itemact.confirm_remove(cx, st, pane(7, "/r/repo"), {}), false, "confirm_remove with nothing armed returns false")
	eq(#rec.runs, 0, "confirm_remove with nothing armed types nothing")
end

-- browser: opens the PR url in prs mode and confirms with a toast
do
	local st = new_state({}, { PR })
	local cx, rec = fake_cx(42)
	local before = #opened
	local ok = itemact.browser(cx, st, "prs", "", 1)
	eq(ok, true, "browser in prs mode returns true")
	eq(#opened, before + 1, "browser runs one open")
	eq(opened[#opened][1], "open", "browser runs open")
	eq(opened[#opened][2], "https://github.com/o/r/pull/12", "browser opens the PR url")
	eq(rec.toasts[1].level, "success", "browser toasts success")
	eq(rec.toasts[1].text, "Opened #12 in browser", "browser success toast text")
end

-- browser: outside prs mode it opens nothing
do
	local st = new_state({ FEAT }, { PR })
	local cx = fake_cx(42)
	local before = #opened
	eq(itemact.browser(cx, st, "worktrees", "", 1), false, "browser in worktrees mode returns false")
	eq(#opened, before, "browser in worktrees mode opens nothing")
end

-- Jira: one issue, the branch it maps to, and a worktree already holding its key.
local ISSUE: issue.Issue = {
	key = "PLAT-123",
	summary = "Add login button",
	status = "In Progress",
	status_category = "indeterminate",
	type = "Story",
	assignee = "Ada",
	project = "PLAT",
	updated = "2026-12-22T10:00:00.000+0000",
	url = "https://example.atlassian.net/browse/PLAT-123",
}
local BRANCH = "feat/PLAT-123-add-login-button"
local WT_PLAT: wt.Worktree = {
	branch = BRANCH,
	path = "/r/plat-123",
	main = false,
	current = false,
	previous = false,
	detached = false,
	subject = "",
}

-- A jira-mode State with every field the Jira code reads.
local function new_jira_state(wts: { wt.Worktree }, issues: { issue.Issue }, status: itemmodel.JiraStatus): State
	return {
		repo = REPO,
		wts = wts,
		prs = {},
		loading = false,
		loaded = true,
		load_error = nil,
		gh_error = nil,
		confirm = nil,
		jira_issues = issues,
		jira_status = status,
		jira_error = nil,
		jira_search = nil,
		jira_types = {},
	}
end

local function busy_pane(id: number, cwd: string): model.Entry
	local p = pane(id, cwd)
	p.busy = true
	return p
end

-- jira Enter, no worktree for the key: types `wt switch -c` for the derived branch
do
	local st = new_jira_state({ MAIN }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "jira", "", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, true, "jira enter without a worktree returns true")
	eq(rec.runs[1].pane, 7, "jira enter without a worktree types into the origin pane")
	eq(rec.runs[1].text, wt.create_command(BRANCH) .. "\r", "jira enter without a worktree creates the branch")
end

-- jira Enter in new space: the space is named after the branch and runs the create
do
	local st = new_jira_state({ MAIN }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	itemact.activate(cx, st, "jira", "", 1, pane(7, "/r/repo"), {}, true)
	eq(rec.created[1].name, "repo · " .. BRANCH, "jira enter in new space names it after the branch")
	eq(rec.created[1].cwd, "/r/repo", "jira enter in new space opens at the repo root")
	eq(rec.runs[1].pane, 42, "jira enter in new space types into the new pane")
	eq(rec.runs[1].text, wt.create_command(BRANCH) .. "\r", "jira enter in new space types the create command")
end

-- jira Enter, worktree already holds the key: switches to it, never creates
do
	local st = new_jira_state({ MAIN, WT_PLAT }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "jira", "", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, true, "jira enter with a worktree returns true")
	eq(#rec.runs, 1, "jira enter with a worktree types one command")
	eq(rec.runs[1].text, "wt switch " .. BRANCH .. "\r", "jira enter with a worktree switches to it")
end

-- jira Enter, logged out: types the login command into the origin pane
do
	local st = new_jira_state({ MAIN }, {}, "logged_out")
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "jira", "", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, true, "jira enter when logged out returns true")
	eq(rec.runs[1].pane, 7, "jira enter when logged out types into the origin pane")
	eq(rec.runs[1].text, "twg login\r", "jira enter when logged out types twg login")
end

-- jira Enter, logged out, busy origin: the login command opens in a new space
do
	local st = new_jira_state({ MAIN }, {}, "logged_out")
	local cx, rec = fake_cx(42)
	itemact.activate(cx, st, "jira", "", 1, busy_pane(7, "/r/repo"), {}, false)
	eq(rec.toasts[1].text, "Pane busy: opened a new space", "jira logged out in a busy pane toasts why")
	eq(rec.created[1].name, "repo", "jira logged out in a busy pane names the space after the repo")
	eq(rec.runs[1].pane, 42, "jira logged out in a busy pane types into the new pane")
	eq(rec.runs[1].text, "twg login\r", "jira logged out in a busy pane types twg login")
end

-- jira Enter, twg missing: toasts the state text and types nothing
do
	local st = new_jira_state({ MAIN }, {}, "missing")
	local cx, rec = fake_cx(42)
	local ok = itemact.activate(cx, st, "jira", "", 1, pane(7, "/r/repo"), {}, false)
	eq(ok, false, "jira enter when twg is missing returns false")
	eq(rec.toasts[1].level, "info", "jira enter when twg is missing toasts info")
	eq(rec.toasts[1].text, itemview.STATE_TEXT.missing, "jira enter when twg is missing toasts the state text")
	eq(#rec.runs, 0, "jira enter when twg is missing types nothing")
end

-- browser in jira mode: opens the issue url and confirms with its key
do
	local st = new_jira_state({ MAIN }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	local before = #opened
	local ok = itemact.browser(cx, st, "jira", "", 1)
	eq(ok, true, "browser in jira mode returns true")
	eq(#opened, before + 1, "browser in jira mode runs one open")
	eq(opened[#opened][2], ISSUE.url, "browser in jira mode opens the issue url")
	eq(rec.toasts[1].level, "success", "browser in jira mode toasts success")
	eq(rec.toasts[1].text, "Opened PLAT-123 in browser", "browser in jira mode success toast text")
end

-- browser in jira mode: an issue with no url opens nothing
do
	local bare = table.clone(ISSUE)
	bare.url = ""
	local st = new_jira_state({ MAIN }, { bare }, "ready")
	local cx, rec = fake_cx(42)
	local before = #opened
	eq(itemact.browser(cx, st, "jira", "", 1), false, "browser in jira mode with no url returns false")
	eq(#opened, before, "browser in jira mode with no url opens nothing")
	eq(rec.toasts[1].level, "error", "browser in jira mode with no url toasts an error")
end

-- jira_cycle_type: Story starts at feat, so the first cycle gives fix, then hotfix
do
	local st = new_jira_state({ MAIN }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	eq(itemact.jira_cycle_type(cx, st, "jira", "", 1), true, "first jira_cycle_type returns true")
	eq(st.jira_types["PLAT-123"], "fix", "first jira_cycle_type moves a Story from feat to fix")
	eq(rec.toasts[1].text, "Branch type: fix", "first jira_cycle_type toasts the new type")
	eq(itemact.jira_cycle_type(cx, st, "jira", "", 1), true, "second jira_cycle_type returns true")
	eq(st.jira_types["PLAT-123"], "hotfix", "second jira_cycle_type moves fix to hotfix")
end

-- jira_cycle_type: refused once a worktree holds the key, type unchanged
do
	local st = new_jira_state({ MAIN, WT_PLAT }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	eq(itemact.jira_cycle_type(cx, st, "jira", "", 1), false, "jira_cycle_type with a worktree returns false")
	eq(st.jira_types["PLAT-123"], nil, "jira_cycle_type with a worktree leaves the type unchanged")
	eq(rec.toasts[1].text, "Worktree already exists: branch type unchanged", "jira_cycle_type with a worktree toast text")
end

-- jira_cycle_type: outside jira mode it does nothing
do
	local st = new_jira_state({ MAIN }, { ISSUE }, "ready")
	local cx, rec = fake_cx(42)
	eq(itemact.jira_cycle_type(cx, st, "worktrees", "", 1), false, "jira_cycle_type outside jira mode returns false")
	eq(st.jira_types["PLAT-123"], nil, "jira_cycle_type outside jira mode leaves the type unchanged")
	eq(#rec.toasts, 0, "jira_cycle_type outside jira mode toasts nothing")
end

print("ok")
