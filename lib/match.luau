--!strict
-- Query parsing, filtering and ranking for fff-nav.
--
-- Hit.indices are 0-based char positions into model.haystack. The helper
-- reports them that way; the Luau fallback converts its 1-based positions
-- to match. The fallback works on bytes, so it is exact for ASCII only.
local model = require("./model")
local helper = require("./helper")

local M = {}
M.NOT_INSTALLED = "helper not installed"

export type Parsed = { fuzzy: string, cwd: { string }, session: { string }, program: { string } }
export type Ctx = { previous_pane: number?, pins: { [string]: boolean }, recent: { [string]: number }, recent_sessions: { [string]: number } }
export type Hit = { entry: model.Entry, score: number, indices: { number }, exact: boolean }
export type Info = { fallback: boolean, reason: string? }
export type Options = { max_typos: number?, limit: number?, home: string? }

type ProcessResult = { status: number?, stdout: string?, stderr: string?, timed_out: boolean? }
type Runner = ({ string }, { stdin: string, timeout_ms: number }, (ProcessResult) -> ()) -> ()
type Scored = { hit: Hit, previous: boolean, pinned: boolean, recent: number, session_recent: number, adjusted: number }

local DEFAULT_LIMIT = 200

-- Typos tolerated by query length. A 2-char query with 2 typos matches
-- everything, so short queries must match exactly.
local function typos_for(len: number): number
	if len <= 3 then
		return 0
	elseif len <= 5 then
		return 1
	end
	return 2
end
local HELPER_TIMEOUT_MS = 1500
local BOUNDARY: { [string]: boolean } = { [" "] = true, ["/"] = true, ["-"] = true, ["_"] = true, ["."] = true }

type Host = { json: { encode: (any) -> string, decode: (string) -> any }, process: { run: Runner } }

-- Test seam: replaces the tern table (json, process.run).
local host_override: Host? = nil

local function host(): Host
	if host_override then
		return host_override
	end
	return tern :: any
end

-- Test seam: replaces tern.process.run.
function M._set_runner(fn: Runner)
	host_override = {
		json = host().json,
		process = { run = fn },
	}
end

-- Test seam: replaces the whole tern table used by this module.
function M._set_host(h: Host)
	host_override = h
end

function M.parse_query(q: string): Parsed
	local parsed: Parsed = { fuzzy = "", cwd = {}, session = {}, program = {} }
	local words: { string } = {}
	for token in string.gmatch(string.lower(q), "%S+") do
		local sigil = string.sub(token, 1, 1)
		local value = string.sub(token, 2)
		if sigil == "/" or sigil == "@" or sigil == "!" then
			if value ~= "" then
				local bucket = if sigil == "/" then parsed.cwd elseif sigil == "@" then parsed.session else parsed.program
				table.insert(bucket, value)
			end
		else
			table.insert(words, token)
		end
	end
	parsed.fuzzy = table.concat(words, " ")
	return parsed
end

local function contains(haystack: string, needle: string): boolean
	return string.find(haystack, needle, 1, true) ~= nil
end

local function cwd_matches(e: model.Entry, needle: string, home: string?): boolean
	if contains(string.lower(e.cwd), needle) then
		return true
	end
	return home ~= nil and contains(string.lower(model.tilde(e.cwd, home)), needle)
end

local function passes(e: model.Entry, p: Parsed, home: string?): boolean
	if e.kind == "dir" and (#p.session > 0 or #p.program > 0) then
		return false
	end
	for _, needle in p.cwd do
		if not cwd_matches(e, needle, home) then
			return false
		end
	end
	for _, needle in p.session do
		if not contains(string.lower(e.session_name), needle) then
			return false
		end
	end
	for _, needle in p.program do
		if not contains(string.lower(e.program), needle) then
			return false
		end
	end
	return true
end

-- Prefix filters only. The fuzzy part is applied by rank.
function M.filter(entries: { model.Entry }, parsed: Parsed, home: string?): { model.Entry }
	local out: { model.Entry } = {}
	for _, e in entries do
		if passes(e, parsed, home) then
			table.insert(out, e)
		end
	end
	return out
end

-- Case-insensitive ordered-subsequence scorer. Returns nil when the query is
-- not a subsequence of text. Indices are 1-based byte positions.
function M.score_fallback(query: string, text: string): (number?, { number })
	local q = string.lower(query)
	local t = string.lower(text)
	local indices: { number } = {}
	local score = 0
	local prev: number? = nil
	local from = 1
	for qi = 1, #q do
		local at = string.find(t, string.sub(q, qi, qi), from, true)
		if at == nil then
			return nil, {}
		end
		local gain = 1
		if prev ~= nil then
			if at == prev + 1 then
				gain += 4
			else
				score -= at - prev - 1
			end
		end
		local before = if at == 1 then " " else string.sub(t, at - 1, at - 1)
		if BOUNDARY[before] then
			gain += 6
		end
		score += gain
		table.insert(indices, at)
		prev = at
		from = at + 1
	end
	return score, indices
end

-- Recency boosts added to fuzzy scores. Frizbee scores are about 16 per
-- matched char, so a pane boost of 45 is worth about three chars. Each step
-- back in recency multiplies the boost by its decay.
local PANE_BONUS = 45
local PANE_DECAY = 0.85
local SESSION_BONUS = 20
local SESSION_DECAY = 0.8

local function scored(e: model.Entry, ctx: Ctx, hit: Hit, previous: boolean): Scored
	local key = model.pin_key(e)
	return {
		hit = hit,
		previous = previous,
		pinned = ctx.pins[key] == true,
		recent = ctx.recent[key] or 0,
		session_recent = ctx.recent_sessions[e.session_name] or 0,
		adjusted = hit.score,
	}
end

-- Maps each positive counter to its rank: 0 for the largest, then 1, and so on.
local function rank_map(values: { number }): { [number]: number }
	table.sort(values, function(a: number, b: number): boolean
		return a > b
	end)
	local ranks: { [number]: number } = {}
	local next_rank = 0
	for _, v in values do
		if v > 0 and ranks[v] == nil then
			ranks[v] = next_rank
			next_rank += 1
		end
	end
	return ranks
end

-- Adds the pane boost (rank among every key in ctx.recent, so a pane's boost
-- does not depend on what else matched) and the space boost (rank among every
-- space in ctx.recent_sessions) to adjusted.
local function apply_recency(list: { Scored }, ctx: Ctx)
	local pane_values: { number } = {}
	for _, n in ctx.recent do
		table.insert(pane_values, n)
	end
	local pane_ranks = rank_map(pane_values)
	local session_values: { number } = {}
	for _, n in ctx.recent_sessions do
		table.insert(session_values, n)
	end
	local session_ranks = rank_map(session_values)
	for _, s in list do
		local pane_rank = pane_ranks[s.recent]
		if pane_rank ~= nil then
			s.adjusted += PANE_BONUS * PANE_DECAY ^ pane_rank
		end
		local session_rank = session_ranks[s.session_recent]
		if session_rank ~= nil then
			s.adjusted += SESSION_BONUS * SESSION_DECAY ^ session_rank
		end
	end
end

-- Fuzzy queries: pinned, adjusted score, recent, index.
-- Empty queries: previous, pinned, recent, session recent, index.
local function sort_scored(list: { Scored }, by_score: boolean)
	table.sort(list, function(a: Scored, b: Scored): boolean
		if by_score then
			if a.pinned ~= b.pinned then
				return a.pinned
			end
			if a.adjusted ~= b.adjusted then
				return a.adjusted > b.adjusted
			end
		else
			if a.previous ~= b.previous then
				return a.previous
			end
			if a.pinned ~= b.pinned then
				return a.pinned
			end
		end
		if a.recent ~= b.recent then
			return a.recent > b.recent
		end
		if not by_score and a.session_recent ~= b.session_recent then
			return a.session_recent > b.session_recent
		end
		return a.hit.entry.index < b.hit.entry.index
	end)
end

local function to_hits(list: { Scored }, limit: number): { Hit }
	local hits: { Hit } = {}
	for i = 1, math.min(#list, limit) do
		hits[i] = list[i].hit
	end
	return hits
end

local function empty_query_list(filtered: { model.Entry }, ctx: Ctx): { Scored }
	local list: { Scored } = {}
	for _, e in filtered do
		local hit: Hit = { entry = e, score = 0, indices = {}, exact = false }
		local previous = ctx.previous_pane ~= nil and e.pane == ctx.previous_pane
		table.insert(list, scored(e, ctx, hit, previous))
	end
	sort_scored(list, false)
	return list
end

local function fallback_list(filtered: { model.Entry }, texts: { string }, fuzzy: string, ctx: Ctx): { Scored }
	local list: { Scored } = {}
	for i, e in filtered do
		local score, at = M.score_fallback(fuzzy, texts[i])
		if score ~= nil then
			local indices: { number } = {}
			for j, pos in at do
				indices[j] = pos - 1
			end
			local hit: Hit = { entry = e, score = score, indices = indices, exact = contains(texts[i], fuzzy) }
			table.insert(list, scored(e, ctx, hit, false))
		end
	end
	apply_recency(list, ctx)
	sort_scored(list, true)
	return list
end

-- Throws on malformed output or an unknown id; the caller falls back.
local function parse_helper(stdout: string, by_id: { [string]: model.Entry }, ctx: Ctx): { Scored }
	local data: any = host().json.decode(stdout)
	local list: { Scored } = {}
	for _, h in data.hits do
		local e = by_id[h.id]
		if e == nil then
			error("unknown id " .. tostring(h.id))
		end
		local hit: Hit = { entry = e, score = h.score, indices = h.indices, exact = h.exact }
		table.insert(list, scored(e, ctx, hit, false))
	end
	return list
end

function M.rank(
	entries: { model.Entry },
	query: string,
	ctx: Ctx,
	opts: Options,
	cb: (hits: { Hit }, info: Info) -> ()
)
	local parsed = M.parse_query(query)
	local filtered = M.filter(entries, parsed, opts.home)
	local limit = opts.limit or DEFAULT_LIMIT

	if parsed.fuzzy == "" then
		cb(to_hits(empty_query_list(filtered, ctx), limit), { fallback = false })
		return
	end
	if #filtered == 0 then
		cb({}, { fallback = false })
		return
	end

	local texts: { string } = {}
	local items: { { id: string, text: string } } = {}
	local by_id: { [string]: model.Entry } = {}
	for i, e in filtered do
		texts[i] = model.haystack(e, opts.home)
		items[i] = { id = e.id, text = texts[i] }
		by_id[e.id] = e
	end

	local done = false
	local function deliver(list: { Scored }, info: Info)
		done = true
		cb(to_hits(list, limit), info)
	end
	local function fall_back(reason: string)
		deliver(fallback_list(filtered, texts, parsed.fuzzy, ctx), { fallback = true, reason = reason })
	end
	local function on_result(result: ProcessResult)
		if result.timed_out then
			fall_back("helper timed out")
			return
		end
		if result.status ~= 0 then
			fall_back("helper exited with status " .. tostring(result.status))
			return
		end
		local ok, list = pcall(parse_helper, result.stdout or "", by_id, ctx)
		if not ok then
			fall_back("bad helper output: " .. tostring(list))
			return
		end
		apply_recency(list, ctx)
		sort_scored(list, true)
		deliver(list, { fallback = false })
	end

	local bin = helper.path()
	if bin == nil then
		fall_back(M.NOT_INSTALLED)
		return
	end
	-- pcall covers a missing binary (tern.process.run raises at the call).
	-- Once cb has run, a failure must surface, not trigger a second cb.
	local ok, err = pcall(function()
		local body = host().json.encode({
			query = parsed.fuzzy,
			max_typos = opts.max_typos or typos_for(#parsed.fuzzy),
			limit = limit,
			items = items,
		})
		host().process.run({ bin }, { stdin = body, timeout_ms = HELPER_TIMEOUT_MS }, on_result)
	end)
	if not ok then
		if done then
			error(err, 0)
		end
		fall_back("helper unavailable: " .. tostring(err))
	end
end

return M
