--!strict
-- Run from the repo root: mise exec -- luau tests/wt_test.luau

local wt = require("../lib/wt")
local model = require("../lib/model")

local function eq(got: any, want: any, what: string)
	if got ~= want then
		error(string.format("FAIL: %s\n  got:  %s\n  want: %s", what, tostring(got), tostring(want)), 2)
	end
end

local function id_of(e: model.Entry?): string?
	if e then
		return e.id
	end
	return nil
end

-- Shaped like `wt list --format json --minimal`. The bare-named item has no
-- worktree and must be skipped; the last one is detached (branch null).
local DOC: any = {
	repo = { default_branch = "main", forge = { name = "github" } },
	items = {
		{
			branch = "main",
			head = { subject = "init" },
			worktree = { path = "/Users/me/proj", main = true, current = false, previous = false, detached = false },
		},
		{
			branch = "feat/PLAT-1",
			head = { subject = "wip" },
			worktree = { path = "/Users/me/proj.feat-PLAT-1", main = false, current = true, previous = false, detached = false },
		},
		{ branch = "old", head = { subject = "gone" } },
		{
			head = { subject = "detached" },
			worktree = { path = "/tmp/det", main = false, current = false, previous = true, detached = true },
		},
	},
}

-- Shaped like `gh pr list --json ...`. #14 lacks headRefName and must be skipped.
local PRS: any = {
	{
		number = 12,
		title = "Add login",
		headRefName = "feat/PLAT-1",
		author = { login = "ada" },
		isDraft = true,
		url = "https://github.com/o/r/pull/12",
		isCrossRepository = false,
	},
	{
		number = 13,
		title = "Fork fix",
		headRefName = "main",
		author = { login = "bob" },
		isDraft = false,
		url = "https://github.com/o/r/pull/13",
		isCrossRepository = true,
	},
	{ number = 14, title = "no branch" },
	{
		number = 15,
		title = "Spike",
		headRefName = "spike/x",
		author = { login = "ada" },
		isDraft = false,
		url = "https://github.com/o/r/pull/15",
		isCrossRepository = false,
	},
}

-- parse_list
do
	local wts, repo, err = wt.parse_list(DOC)
	eq(err, nil, "list parses")
	eq(#wts, 3, "items without worktree.path are skipped")
	if repo == nil then
		error("FAIL: repo missing for a valid list")
	end
	eq(repo.root, "/Users/me/proj", "repo root is the main worktree path")
	eq(repo.name, "proj", "repo name is basename of root")
	eq(repo.default_branch, "main", "default branch")
	eq(wts[1].branch, "main", "main branch")
	eq(wts[1].main, true, "main flag")
	eq(wts[2].branch, "feat/PLAT-1", "feature branch")
	eq(wts[2].path, "/Users/me/proj.feat-PLAT-1", "feature path")
	eq(wts[2].current, true, "current flag")
	eq(wts[2].subject, "wip", "commit subject")
	eq(wts[3].branch, "", "detached branch is empty")
	eq(wts[3].detached, true, "detached flag")
	eq(wts[3].previous, true, "previous flag")
	eq(wts[3].subject, "detached", "detached subject")
end

-- parse_list errors: repo nil, no worktrees
do
	local wts, repo, err = wt.parse_list("nope")
	eq(err ~= nil, true, "non-table document is an error")
	eq(repo, nil, "no repo on malformed document")
	eq(#wts, 0, "no worktrees on malformed document")
end
do
	local _, repo, err = wt.parse_list({ items = 5 })
	eq(err ~= nil, true, "items that is not a list is an error")
	eq(repo, nil, "no repo when items is malformed")
end
do
	local _, repo, err = wt.parse_list({ items = { { branch = "x", worktree = { path = "/a", main = false } } } })
	eq(err ~= nil, true, "no main worktree is an error")
	eq(repo, nil, "no repo without a main worktree")
end

-- parse_prs
do
	local prs, err = wt.parse_prs(PRS)
	eq(err, nil, "prs parse")
	eq(#prs, 3, "PR without headRefName is skipped")
	eq(prs[1].number, 12, "PR number")
	eq(prs[1].title, "Add login", "PR title")
	eq(prs[1].branch, "feat/PLAT-1", "PR branch from headRefName")
	eq(prs[1].author, "ada", "PR author login")
	eq(prs[1].draft, true, "PR draft")
	eq(prs[1].url, "https://github.com/o/r/pull/12", "PR url")
	eq(prs[1].cross_repo, false, "same-repo PR")
	eq(prs[2].cross_repo, true, "cross-repo PR")
	eq(prs[2].draft, false, "ready PR")
	eq(prs[2].author, "bob", "second author")
end
do
	local prs, err = wt.parse_prs({})
	eq(err, nil, "empty list is not an error")
	eq(#prs, 0, "empty list gives no PRs")
end
do
	local _, err = wt.parse_prs(42)
	eq(err ~= nil, true, "non-table gh output is an error")
end

-- worktree_items: PR attaches by branch, never across repos
do
	local wts = wt.parse_list(DOC)
	local prs = wt.parse_prs(PRS)
	local items = wt.worktree_items(wts, prs)
	eq(#items, 3, "one item per worktree")
	eq(items[1].id, "w:main", "id from branch")
	eq(items[1].kind, "worktree", "kind")
	eq(items[1].main, true, "main worktree flag")
	eq(items[1].pr, nil, "cross-repo PR on main is not attached")
	eq(items[2].id, "w:feat/PLAT-1", "feature id")
	local feat_pr = items[2].pr
	if feat_pr == nil then
		error("FAIL: feature worktree has no attached PR", 2)
	end
	eq(feat_pr.number, 12, "same-repo PR attaches by branch")
	eq(items[2].current, true, "current flag")
	eq(items[3].id, "w:/tmp/det", "detached id from path")
	eq(items[3].branch, "", "detached branch")
	eq(items[3].pr, nil, "detached worktree has no PR")
	eq(items[3].path, "/tmp/det", "detached path")
end

-- pr_items: input order, path only for same-repo PRs with a worktree
do
	local wts = wt.parse_list(DOC)
	local prs = wt.parse_prs(PRS)
	local items = wt.pr_items(prs, wts)
	eq(#items, 3, "one item per PR")
	eq(items[1].id, "pr:12", "PR id")
	eq(items[1].kind, "pr", "PR kind")
	eq(items[1].path, "/Users/me/proj.feat-PLAT-1", "PR path from matching worktree")
	eq(items[1].current, true, "PR inherits current from its worktree")
	eq(items[1].main, false, "PR item is never main")
	local own_pr = items[1].pr
	if own_pr == nil then
		error("FAIL: PR item has no attached PR", 2)
	end
	eq(own_pr.number, 12, "PR attached to its own item")
	eq(items[2].id, "pr:13", "cross-repo PR keeps input order")
	eq(items[2].path, nil, "cross-repo PR gets no path even when a worktree has its branch")
	eq(items[3].id, "pr:15", "PR without worktree")
	eq(items[3].path, nil, "PR without worktree has no path")
	eq(items[3].branch, "spike/x", "PR branch")
end

-- haystack: exact lowercase order
do
	local wts = wt.parse_list(DOC)
	local prs = wt.parse_prs(PRS)
	local pr_item = wt.pr_items(prs, wts)[1]
	eq(wt.haystack(pr_item), "feat/plat-1 #12 add login ada proj.feat-plat-1", "PR haystack")
	local main_item = wt.worktree_items(wts, prs)[1]
	eq(wt.haystack(main_item), "main proj", "main worktree haystack")
	local det_item = wt.worktree_items(wts, prs)[3]
	eq(wt.haystack(det_item), "det", "detached haystack uses path basename")
end

-- quote: bare when safe, single-quoted otherwise
do
	eq(wt.quote("main"), "main", "plain word is bare")
	eq(wt.quote("feat/PLAT-1"), "feat/PLAT-1", "slash and case stay bare")
	eq(wt.quote("a%b"), "a%b", "percent is bare")
	eq(wt.quote(""), "''", "empty becomes empty quotes")
	eq(wt.quote("fix login"), "'fix login'", "space is quoted")
	eq(wt.quote("it's"), "'it'\\''s'", "single quote is escaped")
	eq(wt.quote("a$b"), "'a$b'", "dollar is quoted")
end

-- switch_command: worktree, PR with path, PR without path, cross-repo PR, detached
do
	local wts = wt.parse_list(DOC)
	local prs = wt.parse_prs(PRS)
	local wt_items = wt.worktree_items(wts, prs)
	local pr_items = wt.pr_items(prs, wts)
	eq(wt.switch_command(wt_items[2]), "wt switch feat/PLAT-1", "worktree switches by branch")
	eq(wt.switch_command(pr_items[1]), "wt switch feat/PLAT-1", "PR with path switches by branch")
	eq(wt.switch_command(pr_items[3]), "wt switch pr:15", "PR without path uses pr:N")
	eq(wt.switch_command(pr_items[2]), "wt switch pr:13", "cross-repo PR uses pr:N")
	eq(wt.switch_command(wt_items[3]), "wt switch /tmp/det", "detached worktree switches by path")

	local spaced: wt.Item = {
		id = "w:/tmp/my dir",
		kind = "worktree",
		branch = "",
		path = "/tmp/my dir",
		pr = nil,
		main = false,
		current = false,
	}
	eq(wt.switch_command(spaced), "wt switch '/tmp/my dir'", "detached path with space is quoted")

	local spaced_branch: wt.Item = {
		id = "w:fix login",
		kind = "worktree",
		branch = "fix login",
		path = "/tmp/fix",
		pr = nil,
		main = false,
		current = false,
	}
	eq(wt.switch_command(spaced_branch), "wt switch 'fix login'", "branch with space is quoted")
end

-- create_command, remove_command
do
	eq(wt.create_command("fix login"), "wt switch -c 'fix login'", "create quotes branch")
	eq(wt.create_command("feat/x"), "wt switch -c feat/x", "create keeps plain branch bare")
	local wts = wt.parse_list(DOC)
	local items = wt.worktree_items(wts, wt.parse_prs(PRS))
	eq(wt.remove_command(items[2]), "wt remove feat/PLAT-1", "remove by branch")
	eq(wt.remove_command(items[3]), "wt remove /tmp/det", "remove detached by path")
end

-- colon_command: the typed rest, trimmed; nil when empty
do
	eq(wt.colon_command("  list --full  "), "wt list --full", "colon trims and prefixes")
	eq(wt.colon_command("   "), nil, "blank colon command is nil")
	eq(wt.colon_command(""), nil, "empty colon command is nil")
end

-- session_name
do
	local repo: wt.Repo = { root = "/Users/me/proj", name = "proj", default_branch = "main" }
	local wts = wt.parse_list(DOC)
	local items = wt.worktree_items(wts, wt.parse_prs(PRS))
	eq(wt.session_name(repo, items[2]), "proj · feat/PLAT-1", "session name is repo · branch")
	eq(wt.session_name(repo, items[3]), "proj · det", "detached session name uses path basename")
end

-- entry_in: path boundary, pane-only, host_down ignored
do
	local function entry(kind: "pane" | "dir", id: string, cwd: string, host_down: string?): model.Entry
		return {
			kind = kind,
			id = id,
			session_name = "S",
			tab_title = "T",
			cwd = cwd,
			program = "zsh",
			title = "",
			focused = false,
			busy = false,
			command = "",
			index = 1,
			host_down = host_down,
		}
	end

	local entries = {
		entry("dir", "d:/a/b", "/a/b"),
		entry("pane", "p:1", "/a/bc"),
		entry("pane", "p:2", "/a/b/src"),
	}
	eq(id_of(wt.entry_in(entries, "/a/b")), "p:2", "subdirectory matches, sibling prefix does not, dir entries ignored")
	eq(id_of(wt.entry_in({ entry("pane", "p:5", "/a/b") }, "/a/b")), "p:5", "exact cwd matches")
	eq(
		id_of(wt.entry_in({ entry("pane", "p:3", "/a/b", "ssh-host"), entry("pane", "p:4", "/a/b") }, "/a/b")),
		"p:4",
		"host_down pane is skipped"
	)
	eq(id_of(wt.entry_in({ entry("pane", "p:3", "/a/b", "ssh-host") }, "/a/b")), nil, "only host_down match gives nil")
	eq(id_of(wt.entry_in(entries, "/z")), nil, "no match gives nil")
	eq(id_of(wt.entry_in(entries, "")), nil, "empty path gives nil")
	eq(id_of(wt.entry_in({ entry("pane", "p:6", "/x") }, "/")), "p:6", "root path matches below it")
end

print("ok")
