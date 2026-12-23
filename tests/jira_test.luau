--!strict
-- Run from repo root: mise exec -- luau tests/jira_test.luau
-- A fake process runner and decoder stand in for tern.process and tern.json,
-- so no `twg` binary or Atlassian login is needed.

local jira = require("../lib/jira")
local issue = require("../lib/issue")
local fixtures = require("./fixtures/jira") :: any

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

local function same_list(a: { string }, b: { string }): boolean
	if #a ~= #b then
		return false
	end
	for i, v in ipairs(a) do
		if v ~= b[i] then
			return false
		end
	end
	return true
end

local function has(list: { string }, want: string): boolean
	for _, v in ipairs(list) do
		if v == want then
			return true
		end
	end
	return false
end

local function ends_with(s: string, suffix: string): boolean
	return string.sub(s, -#suffix) == suffix
end

local function nth(list: { issue.Issue }, i: number): issue.Issue?
	return list[i]
end

type ProcessResult = { status: number?, stdout: string?, stderr: string?, timed_out: boolean? }
type RunOptions = { timeout_ms: number, cwd: string? }
type Runner = ({ string }, RunOptions, (ProcessResult) -> ()) -> ()

-- Every argv the module ran, across all cases.
local seen: { { string } } = {}
local decode_calls = 0

-- Decoded documents, keyed by the stdout text the fake runner returns.
local function decode(s: string): any
	decode_calls += 1
	if s == "STUB" then
		return fixtures.query
	end
	if s == "SEARCH" then
		return fixtures.search
	end
	if s == "GET" then
		return fixtures.get
	end
	if s == "EMPTY" then
		return {}
	end
	error("not json: " .. s, 0)
end

local function use(run: Runner)
	jira._set_host({
		process = {
			run = function(argv: { string }, opts: RunOptions, cb: (ProcessResult) -> ())
				table.insert(seen, argv)
				run(argv, opts, cb)
			end,
		},
		json = { decode = decode },
	})
end

-- Calls `start` with a callback and returns the one Result it got plus how
-- many times it was called. A missing callback reads as an error.
local function run_collect(start: ((jira.Result) -> ()) -> ()): (jira.Result, number)
	local box: { result: jira.Result?, calls: number } = { result = nil, calls = 0 }
	start(function(r: jira.Result)
		box.calls += 1
		box.result = r
	end)
	local r = box.result
	if r == nil then
		return { status = "error", issues = {}, err = "no callback" }, box.calls
	end
	return r, box.calls
end

-- parse_list on the query fixture: four open issues, all with the expected fields.
do
	local issues, err = jira.parse_list(fixtures.query)
	eq("parse_list(query): no error", err, nil)
	eq("parse_list(query): 4 issues", #issues, 4)
	local first = nth(issues, 1)
	eq("query first: key", first and first.key, "DEMO-101")
	eq("query first: summary", first and first.summary, "Sample issue 1")
	eq("query first: status", first and first.status, "In Development")
	eq("query first: status_category", first and first.status_category, "indeterminate")
	eq("query first: type", first and first.type, "Task")
	eq("query first: priority", first and first.priority, "Medium")
	eq("query first: assignee", first and first.assignee, "Alex Example")
	eq("query first: project", first and first.project, "DEMO")
	check("query first: url ends /browse/DEMO-101", first ~= nil and ends_with(first.url, "/browse/DEMO-101"))
end

-- parse_list on the unassigned fixture: no assignee key means nil.
do
	local issues, err = jira.parse_list(fixtures.unassigned)
	eq("parse_list(unassigned): no error", err, nil)
	check("parse_list(unassigned): has rows", #issues >= 1)
	local first = nth(issues, 1)
	eq("unassigned first: key", first and first.key, "DEMO-108")
	eq("unassigned first: assignee is nil", first and first.assignee, nil)
end

-- parse_list on the search fixture.
do
	local issues, err = jira.parse_list(fixtures.search)
	eq("parse_list(search): no error", err, nil)
	eq("parse_list(search): 3 issues", #issues, 3)
	local first = nth(issues, 1)
	eq("search first: key", first and first.key, "DEMO-105")
	eq("search first: assignee", first and first.assignee, "Sam Example")
end

-- parse_list defensive reads: rows without a key are dropped, wrong-typed
-- fields fall back to defaults instead of raising.
do
	local issues, err = jira.parse_list({
		data = {
			issues = {
				{ summary = "no key" },
				{
					key = "A-1",
					status = 5,
					assignee = "not a table",
					priority = { name = "" },
					issueType = "not a table",
				},
			},
		},
	})
	eq("parse_list: rows without a key are skipped", err, nil)
	eq("parse_list: only the keyed row remains", #issues, 1)
	local row = nth(issues, 1)
	eq("parse_list: wrong-typed status defaults to empty", row and row.status, "")
	eq("parse_list: non-table assignee reads as nil", row and row.assignee, nil)
	eq("parse_list: empty priority name reads as nil", row and row.priority, nil)
	eq("parse_list: non-table issueType defaults to empty", row and row.type, "")
end

-- parse_list rejects documents without a data.issues array.
do
	local issues, err = jira.parse_list({})
	eq("parse_list({}): error", err, "unexpected twg output")
	eq("parse_list({}): no issues", #issues, 0)
	local nil_issues, nil_err = jira.parse_list(nil)
	eq("parse_list(nil): error", nil_err, "unexpected twg output")
	eq("parse_list(nil): no issues", #nil_issues, 0)
	local no_list, no_list_err = jira.parse_list({ data = {} })
	eq("parse_list({data={}}): error", no_list_err, "unexpected twg output")
	eq("parse_list({data={}}): no issues", #no_list, 0)
	local bad_list, bad_list_err = jira.parse_list({ data = { issues = "x" } })
	eq("parse_list(issues is a string): error", bad_list_err, "unexpected twg output")
	eq("parse_list(issues is a string): no issues", #bad_list, 0)
end

-- parse_get reads the single issue in data[1] and maps issuetype to type.
do
	local got, err = jira.parse_get(fixtures.get)
	eq("parse_get(get): no error", err, nil)
	eq("parse_get(get): key", got and got.key, "DEMO-101")
	eq("parse_get(get): issuetype maps to type", got and got.type, "Task")
	eq("parse_get(get): project", got and got.project, "DEMO")
	check("parse_get(get): url ends /browse/DEMO-101", got ~= nil and ends_with(got.url, "/browse/DEMO-101"))
end

do
	local got, err = jira.parse_get({ data = {} })
	eq("parse_get({data={}}): error", err, "unexpected twg output")
	eq("parse_get({data={}}): nil issue", got, nil)
	local nil_got, nil_err = jira.parse_get(nil)
	eq("parse_get(nil): error", nil_err, "unexpected twg output")
	eq("parse_get(nil): nil issue", nil_got, nil)
	-- A query document has data.issues, not an array in data: nothing at data[1].
	local list_got, list_err = jira.parse_get(fixtures.query)
	eq("parse_get(query doc): error", list_err, "unexpected twg output")
	eq("parse_get(query doc): nil issue", list_got, nil)
end

-- Argv builders: exact tables, and only the three allowed subcommands.
do
	eq("LIST_LIMIT is 50", jira.LIST_LIMIT, 50)
	eq("SEARCH_LIMIT is 20", jira.SEARCH_LIMIT, 20)
	check(
		"list_argv exact",
		same_list(jira.list_argv(50), {
			"twg",
			"jira",
			"workitem",
			"query",
			"assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC",
			"-n",
			"50",
			"-o",
			"json",
			"--output-summary",
			"none",
		})
	)
	check(
		"search_argv exact",
		same_list(jira.search_argv("payments", 20), {
			"twg",
			"jira",
			"workitem",
			"search",
			"payments",
			"-n",
			"20",
			"-o",
			"json",
			"--output-summary",
			"none",
		})
	)
	check(
		"get_argv exact",
		same_list(jira.get_argv("DEMO-101"), {
			"twg",
			"jira",
			"workitem",
			"get",
			"DEMO-101",
			"-o",
			"json",
			"--output-summary",
			"none",
		})
	)
end

-- classify maps exit codes; a nil exit code means the process never ran.
do
	eq("classify(0) = ok", jira.classify(0, nil), "ok")
	eq("classify(77) = logged_out", jira.classify(77, nil), "logged_out")
	eq("classify(nil) = missing", jira.classify(nil, nil), "missing")
	eq("classify(1) = error", jira.classify(1, "boom"), "error")
	eq("classify(2) = error", jira.classify(2, nil), "error")
end

-- list on a successful run: decoded once, four issues, one callback.
do
	decode_calls = 0
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "STUB" })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("list ok: status", r.status, "ok")
	eq("list ok: 4 issues", #r.issues, 4)
	eq("list ok: decoded once", decode_calls, 1)
	eq("list ok: callback once", calls, 1)
	eq("list ok: err nil", r.err, nil)
end

-- logged out: no decode, no issues, one callback.
do
	decode_calls = 0
	use(function(_argv, _opts, cb)
		cb({ status = 77, stderr = "not logged in" })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("logged out: status", r.status, "logged_out")
	eq("logged out: no issues", #r.issues, 0)
	eq("logged out: never decoded", decode_calls, 0)
	eq("logged out: callback once", calls, 1)
end

-- timed out: error, callback once.
do
	use(function(_argv, _opts, cb)
		cb({ timed_out = true })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("timed out: status", r.status, "error")
	eq("timed out: err", r.err, "twg timed out")
	eq("timed out: callback once", calls, 1)
end

-- malformed JSON on exit 0: decode raises, reported as an error.
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "BAD" })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("malformed: status", r.status, "error")
	eq("malformed: err", r.err, "twg printed malformed JSON")
	eq("malformed: callback once", calls, 1)
end

-- exit 0 with empty stdout: nothing to decode.
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "" })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("empty stdout: status", r.status, "error")
	eq("empty stdout: err", r.err, "twg printed no output")
	eq("empty stdout: callback once", calls, 1)
end

-- exit 0 with a document the parser rejects: error, not ok.
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "EMPTY" })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("unparsable doc: status", r.status, "error")
	eq("unparsable doc: err", r.err, "unexpected twg output")
	eq("unparsable doc: callback once", calls, 1)
end

-- non-zero exit: the first stderr line, trimmed, is the error.
do
	use(function(_argv, _opts, cb)
		cb({ status = 1, stderr = "boom\n" })
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("stderr: status", r.status, "error")
	eq("stderr: err", r.err, "boom")
	eq("stderr: callback once", calls, 1)
end

-- run raises before it calls back: twg could not start.
do
	use(function(_argv, _opts, _cb)
		error("spawn twg: ENOENT", 0)
	end)
	local r, calls = run_collect(function(cb)
		jira.list(jira.LIST_LIMIT, cb)
	end)
	eq("raise: status", r.status, "missing")
	eq("raise: err", r.err, "twg not found")
	eq("raise: callback once", calls, 1)
end

-- get: the single issue is wrapped into the issues list.
do
	decode_calls = 0
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "GET" })
	end)
	local r, calls = run_collect(function(cb)
		jira.get("DEMO-101", cb)
	end)
	eq("get ok: status", r.status, "ok")
	eq("get ok: one issue", #r.issues, 1)
	eq("get ok: key", r.issues[1] and r.issues[1].key, "DEMO-101")
	eq("get ok: callback once", calls, 1)
end

-- search: passes the text through to twg and maps the search document.
do
	use(function(_argv, _opts, cb)
		cb({ status = 0, stdout = "SEARCH" })
	end)
	local r, calls = run_collect(function(cb)
		jira.search("payments", jira.SEARCH_LIMIT, cb)
	end)
	eq("search ok: status", r.status, "ok")
	eq("search ok: 3 issues", #r.issues, 3)
	eq("search ok: callback once", calls, 1)
	local last = seen[#seen]
	eq("search ran the search subcommand", last and last[4], "search")
	eq("search passed the text", last and last[5], "payments")
end

-- Only the three builders may ever run; `twg login` is interactive and never spawned.
do
	check("runner was called", #seen > 0)
	for _, argv in ipairs(seen) do
		eq("every argv starts with twg", argv[1], "twg")
		check("no argv runs twg login", not has(argv, "login"))
	end
end

-- twg is a mise shim: it runs from HOME so an untrusted mise.toml elsewhere cannot break it.
do
	local got_cwd: string? = "unset"
	jira._set_host({
		process = {
			run = function(_argv: { string }, opts: RunOptions, cb: (ProcessResult) -> ())
				got_cwd = opts.cwd
				cb({ status = 77, stdout = "", stderr = "", timed_out = false })
			end,
		},
		json = { decode = decode },
		getenv = function(name: string): string?
			return if name == "HOME" then "/home/x" else nil
		end,
	})
	run_collect(function(cb)
		jira.list(5, cb)
	end)
	eq("run: cwd is HOME", got_cwd, "/home/x")
end

if failures == 0 then
	print("ok")
end
