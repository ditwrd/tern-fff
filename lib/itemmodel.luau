--!strict
-- View model for the worktrunk picker modes (worktrees and PRs). Holds what
-- `wt` and `gh` returned and turns it into the rows, hints and bar text the
-- picker shows. Process calls go through lib/repo.luau's seam, so this module
-- stays free of the `tern` global.

local branch = require("./branch")
local itemview = require("./itemview")
local repo = require("./repo")
local wt = require("./wt")

local M = {}

export type Mode = "worktrees" | "prs"
export type State = {
	repo: wt.Repo?,
	wts: { wt.Worktree },
	prs: { wt.Pr },
	loading: boolean,
	loaded: boolean,
	load_error: string?,
	gh_error: string?,
	confirm: wt.Item?,
}
export type View = {
	rows: { itemview.ItemRow },
	selected: number,
	shown: number,
	total: number,
	placeholder: string,
	hints: { { keys: string, label: string } },
	empty: string,
	bar_text: string,
	bar_kind: string,
}

-- Rows past this cap are not built, so a repo with many PRs costs the same per keystroke.
local MAX_ROWS = 200
local NOT_A_REPO = "not a git repo"

local WORKTREE_PLACEHOLDER = "worktrunk branch, #pr, or :command"
local PR_PLACEHOLDER = "pull request title, #number, branch"
local WORKTREE_HINTS = {
	{ keys = "↵", label = "switch" },
	{ keys = "⇧↵", label = "new space" },
	{ keys = "ctrl+n", label = "create" },
	{ keys = "ctrl+x", label = "remove" },
	{ keys = "ctrl+p", label = "prs" },
	{ keys = "ctrl+g", label = "panes" },
	{ keys = "esc", label = "close" },
}
local PR_HINTS = {
	{ keys = "↵", label = "switch" },
	{ keys = "⇧↵", label = "new space" },
	{ keys = "ctrl+b", label = "browser" },
	{ keys = "ctrl+t", label = "worktrunk" },
	{ keys = "ctrl+g", label = "panes" },
	{ keys = "esc", label = "close" },
}

function M.new(): State
	return {
		repo = nil,
		wts = {},
		prs = {},
		loading = false,
		loaded = false,
		load_error = nil,
		gh_error = nil,
		confirm = nil,
	}
end

-- wt words "not a git repo" several ways; the picker shows one short form.
local function load_failure(err: string?): string
	local text = err or "worktrunk (wt) failed"
	if string.find(text, "not a git", 1, true) ~= nil then
		return NOT_A_REPO
	end
	return text
end

-- Loads worktrees for `cwd`, then PRs in the background. Runs once per state.
-- `loading` stays set until the PRs settle, so the PR mode can tell "still
-- fetching" from "fetched, none open".
function M.load(st: State, cwd: string?, on_change: () -> ())
	if st.loaded or st.loading then
		return
	end
	if cwd == nil or cwd == "" then
		st.load_error = NOT_A_REPO
		st.loaded = true
		on_change()
		return
	end
	st.loading = true
	repo.load_worktrees(cwd, function(wts, r, err)
		if r == nil then
			st.load_error = load_failure(err)
			st.loaded = true
			st.loading = false
			on_change()
			return
		end
		st.repo = r
		st.wts = wts
		st.prs = repo.cached_prs(r.root) or {}
		st.loaded = true
		on_change()
		repo.load_prs(r, function(prs, perr)
			-- A failed refresh keeps the cached list; only the error is recorded.
			if perr ~= nil then
				st.gh_error = perr
			else
				st.prs = prs
				st.gh_error = nil
			end
			st.loading = false
			on_change()
		end)
	end)
end

-- ":" in worktrees mode runs a worktrunk command instead of filtering rows.
local function is_command(query: string): boolean
	return string.sub(query, 1, 1) == ":"
end

-- "#" in worktrees mode searches open pull requests instead of worktrees: "#123"
-- by number, "#auth" by title, branch or author, a bare "#" lists them all.
-- Returns the text to rank PRs by, or nil when the query is not a PR search.
function M.pr_query(query: string): string?
	if string.sub(query, 1, 1) ~= "#" then
		return nil
	end
	local rest = string.match(string.sub(query, 2), "^%s*(.-)%s*$") or ""
	if string.match(rest, "^%d+$") ~= nil then
		return "#" .. rest
	end
	return rest
end

-- The text rows are ranked and highlighted by.
local function needle(mode: Mode, query: string): string
	if mode == "worktrees" then
		return M.pr_query(query) or query
	end
	return query
end

function M.items(st: State, mode: Mode, query: string): { wt.Item }
	if mode == "worktrees" then
		if is_command(query) then
			return {}
		end
		if M.pr_query(query) ~= nil then
			return itemview.rank(wt.pr_items(st.prs, st.wts), needle(mode, query))
		end
		return itemview.rank(wt.worktree_items(st.wts, st.prs), query)
	end
	return itemview.rank(wt.pr_items(st.prs, st.wts), query)
end

local function clamp_selected(selected: number, shown: number): number
	return math.clamp(selected, 1, math.max(shown, 1))
end

local function empty_text(st: State, mode: Mode, shown: number): string
	if shown > 0 then
		return ""
	end
	if st.load_error ~= nil then
		return st.load_error
	end
	if mode == "worktrees" then
		return if st.loading then "Loading worktrunk..." else "No matches"
	end
	if st.gh_error ~= nil and #st.prs == 0 then
		return "gh: " .. st.gh_error
	end
	return if st.loading then "Loading pull requests..." else "No matches"
end

-- Confirm wins over everything. Only worktrees mode has a create hint or a command line.
local function bar_for(st: State, mode: Mode, query: string): (string, string)
	local confirm = st.confirm
	if confirm ~= nil then
		local label = if confirm.branch ~= "" then confirm.branch else (confirm.path or "")
		return "Remove " .. label .. "?  ↵ yes, any other key cancels", "confirm"
	end
	if mode ~= "worktrees" or query == "" then
		return "", ""
	end
	if M.pr_query(query) ~= nil then
		return "Pull requests: ↵ switches to the selected one", "info"
	end
	if is_command(query) then
		local command = wt.colon_command(string.sub(query, 2))
		if command == nil then
			return "Type a worktrunk command after :", "info"
		end
		return "↵ run: " .. command, "info"
	end
	return "ctrl+n create: " .. (branch.normalize(query) or "invalid name"), "info"
end

function M.view(st: State, mode: Mode, query: string, selected: number): View
	local items = M.items(st, mode, query)
	local total = #items
	local shown = math.min(total, MAX_ROWS)
	local rows: { itemview.ItemRow } = {}
	for i = 1, shown do
		rows[i] = itemview.row(items[i], needle(mode, query), i)
	end
	local text, kind = bar_for(st, mode, query)
	local worktrees = mode == "worktrees"
	return {
		rows = rows,
		selected = clamp_selected(selected, shown),
		shown = shown,
		total = total,
		placeholder = if worktrees then WORKTREE_PLACEHOLDER else PR_PLACEHOLDER,
		hints = if worktrees then WORKTREE_HINTS else PR_HINTS,
		empty = empty_text(st, mode, shown),
		bar_text = text,
		bar_kind = kind,
	}
end

-- The item behind the row `selected` points at in M.view, or nil with no rows.
function M.selected_item(st: State, mode: Mode, query: string, selected: number): wt.Item?
	local items = M.items(st, mode, query)
	local shown = math.min(#items, MAX_ROWS)
	if shown == 0 then
		return nil
	end
	return items[clamp_selected(selected, shown)]
end

return M
