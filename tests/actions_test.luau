--!strict
-- Run from repo root: mise exec -- luau tests/actions_test.luau

local actions = require("../lib/actions")
local model = require("../lib/model")
local wt = require("../lib/wt")

local function eq(got: any, want: any, what: string)
	if got ~= want then
		error(string.format("FAIL: %s\n got: %s\n want: %s", what, tostring(got), tostring(want)), 2)
	end
end

local REPO: wt.Repo = { root = "/r/repo", name = "repo", default_branch = "main" }
local ITEM: wt.Item = {
	id = "w:feat",
	kind = "worktree",
	branch = "feat",
	path = "/r/feat",
	pr = nil,
	main = false,
	current = false,
}

local function pane(id: number, cwd: string, overrides: { [string]: any }?): model.Entry
	local e: model.Entry = {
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
	for k, v in pairs(overrides or {}) do
		(e :: any)[k] = v
	end
	return e
end

type Record = {
	runs: { { pane: number, text: string } },
	toasts: { { level: string, text: string, sub: string? } },
	created: { { name: string, cwd: string } },
}

-- Fake cx. `focused` is the pane cx.session:focused() reports. The error
-- arguments make the matching call raise, like a failing Tern call would.
local function fake_cx(focused: number, create_error: string?, run_error: string?): (any, Record)
	local rec: Record = { runs = {}, toasts = {}, created = {} }
	local cx: any = {}
	function cx:run(id: number, text: string)
		if run_error ~= nil then
			error(run_error, 0)
		end
		table.insert(rec.runs, { pane = id, text = text })
	end
	function cx:toast(level: string, text: string, sub: string?)
		table.insert(rec.toasts, { level = level, text = text, sub = sub })
	end
	cx.sessions = {}
	function cx.sessions:create(opts: { name: string, cwd: string })
		if create_error ~= nil then
			error(create_error, 0)
		end
		table.insert(rec.created, { name = opts.name, cwd = opts.cwd })
	end
	cx.session = {}
	function cx.session:focused(): number
		return focused
	end
	return cx, rec
end

-- pane_ready: only an idle shell takes typed text
do
	eq(actions.pane_ready(pane(1, "/r/feat")), true, "idle shell is ready")
	eq(actions.pane_ready(pane(1, "/r/feat", { busy = true })), false, "busy pane is not ready")
	eq(actions.pane_ready(pane(1, "/r/feat", { at_prompt = false })), false, "pane not at a prompt is not ready")
	eq(actions.pane_ready(pane(1, "/r/feat", { program = "nvim" })), false, "editor is not ready")
	eq(actions.pane_ready(pane(1, "/r/feat", { host_down = "offline" })), false, "host down is not ready")
	eq(actions.pane_ready(nil), false, "nil origin is not ready")
end

-- target_for / target_for_command: naming
do
	local t = actions.target_for(REPO, ITEM)
	eq(t.command, "wt switch feat", "target_for command")
	eq(t.session_name, "repo · feat", "target_for session name")
	eq(t.path, "/r/feat", "target_for path")
	eq(t.repo.root, "/r/repo", "target_for repo root")

	local c = actions.target_for_command(REPO, "wt switch -c new", "new")
	eq(c.session_name, "repo · new", "target_for_command names the space after the branch")
	eq(c.path, nil, "target_for_command has no path")
	eq(c.command, "wt switch -c new", "target_for_command keeps the command")

	eq(actions.target_for_command(REPO, "wt list", "").session_name, "repo", "empty branch names the repo")
end

-- switch_pane: idle origin pane gets the command typed in
do
	local cx, rec = fake_cx(42)
	eq(
		actions.switch_pane(cx, pane(7, "/r/repo"), {}, actions.target_for(REPO, ITEM)),
		true,
		"idle shell switch returns true"
	)
	eq(#rec.runs, 1, "idle shell gets one typed command")
	eq(rec.runs[1].pane, 7, "command typed into the origin pane")
	eq(rec.runs[1].text, "wt switch feat\r", "command ends in a carriage return")
	eq(#rec.toasts, 0, "no toast on an idle switch")
	eq(#rec.created, 0, "no new session on an idle switch")
end

-- switch_pane: busy origin falls back to a new space with an info toast
do
	local cx, rec = fake_cx(42)
	local ok = actions.switch_pane(cx, pane(7, "/r/repo", { busy = true }), {}, actions.target_for(REPO, ITEM))
	eq(ok, true, "busy pane falls back and returns true")
	eq(rec.toasts[1].level, "info", "busy fallback toast level")
	eq(rec.toasts[1].text, "Pane busy: opened a new space", "busy fallback toast text")
	eq(rec.created[1].name, "repo · feat", "busy fallback names the space")
	eq(rec.created[1].cwd, "/r/repo", "busy fallback opens at the repo root")
	eq(#rec.runs, 1, "only the new space gets input")
	eq(rec.runs[1].pane, 42, "command goes to the new space's pane")
	eq(rec.runs[1].text, "wt switch feat\r", "fallback types the command")
end

-- switch_pane: a failing run is toasted and does not open a new space
do
	local cx, rec = fake_cx(42, nil, "no pty")
	eq(
		actions.switch_pane(cx, pane(7, "/r/repo"), {}, actions.target_for(REPO, ITEM)),
		false,
		"run failure returns false"
	)
	eq(rec.toasts[1].level, "error", "run failure toasts an error")
	eq(rec.toasts[1].sub, "no pty", "run failure carries the error text")
	eq(#rec.created, 0, "run failure does not open a new space")
end

-- new_space: an existing pane inside the worktree is jumped to, not recreated
do
	local real = (actions :: any)._navigate
	local navigated: { any } = {}
	(actions :: any)._navigate = function(_cx: any, entry: model.Entry, _entries: { model.Entry }): boolean
		table.insert(navigated, entry.pane)
		return true
	end
	local cx, rec = fake_cx(42)
	local ok = actions.new_space(cx, { pane(5, "/r/feat/src") }, actions.target_for(REPO, ITEM))
	;(actions :: any)._navigate = real

	eq(ok, true, "dedupe returns the navigate result")
	eq(#navigated, 1, "dedupe navigates once")
	eq(navigated[1], 5, "dedupe jumps to the pane inside the worktree")
	eq(#rec.created, 0, "dedupe creates no session")
	eq(#rec.runs, 0, "dedupe types nothing")
end

-- new_space: create path runs the command in the new session's focused pane
do
	local cx, rec = fake_cx(42)
	eq(actions.new_space(cx, {}, actions.target_for(REPO, ITEM)), true, "create path returns true")
	eq(rec.created[1].name, "repo · feat", "new space name")
	eq(rec.created[1].cwd, "/r/repo", "new space opens at the repo root")
	eq(rec.runs[1].pane, 42, "command runs in the new session's focused pane")
	eq(rec.runs[1].text, "wt switch feat\r", "command typed with a carriage return")
end

-- new_space: a failing sessions:create is toasted as an error and returns false
do
	local cx, rec = fake_cx(42, "boom")
	eq(actions.new_space(cx, {}, actions.target_for(REPO, ITEM)), false, "create failure returns false")
	eq(rec.toasts[1].level, "error", "create failure toasts an error")
	eq(rec.toasts[1].text, "Could not open space", "create failure toast text")
	eq(rec.toasts[1].sub, "boom", "create failure carries the error text")
	eq(#rec.runs, 0, "create failure types nothing")
end

-- new_space: long error text is cut to 120 characters
do
	local cx, rec = fake_cx(42, string.rep("x", 300))
	actions.new_space(cx, {}, actions.target_for(REPO, ITEM))
	eq(#(rec.toasts[1].sub or ""), 120, "error text is cut to 120 characters")
end

print("ok")
