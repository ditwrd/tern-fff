--!strict
-- Locates and installs the fff-nav-match helper.
--
-- Lookup order: a dev build at <plugin.dir>/bin/fff-nav-match, then the cached
-- release download at <plugin.data>/helper/<V>/<target>/fff-nav-match.
-- `ensure` downloads the release tarball for this machine, checks it against
-- SHA256SUMS, extracts it and moves it into the cache. Every step runs in a
-- process callback: timers do not fire while the UI is idle (notes/live-verify.md).
local M = {}

local HELPER_VERSION = "0.1.0"
M.HELPER_VERSION = HELPER_VERSION

local BINARY = "fff-nav-match"
local DEV_SUBPATH = "/bin/" .. BINARY
local CACHE_SUBPATH = "/helper/" .. HELPER_VERSION
local RELEASE_BASE = "https://github.com/ditwrd/tern-fff/releases/download/v" .. HELPER_VERSION
-- Testing hook: a directory holding the release assets, replacing RELEASE_BASE.
local RELEASE_BASE_ENV = "FFF_NAV_RELEASE_BASE"
local SUMS_NAME = "SHA256SUMS"
local SUMS_MAX_BYTES = 64 * 1024
local QUICK_MS = 10000
local TRANSFER_MS = 130000
local TARGETS = { "aarch64-apple-darwin", "x86_64-apple-darwin", "x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu" }

export type ProcessResult = { status: number?, stdout: string?, stderr: string?, timed_out: boolean? }
export type ProcOpts = { stdin: string?, timeout_ms: number? }
type Cont = (ProcessResult, any?) -> ()
type Runner = ({ string }, ProcOpts?, Cont) -> ()
export type Host = {
	fs: {
		read: (string, number?) -> string,
		exists: (string) -> boolean,
		mkdir: (string) -> (),
		remove: (string) -> (),
	},
	process: { run: Runner },
	plugin: { dir: string, data: string },
	getenv: (string) -> string?,
	now: () -> number,
}
-- cx is a window cx when the step ran in the window, nil on the host.
export type Callback = (path: string?, err: string?, cx: any?) -> ()

-- Test seam: replaces the tern table. Without an override and without a
-- global `tern` (plain luau runs), the helper reports itself absent.
local host_override: Host? = nil

function M._set_host(h: Host?)
	host_override = h
end

local function host(): Host?
	if host_override ~= nil then
		return host_override
	end
	local t: any = tern
	return t
end

local function trim(s: string): string
	local out = string.gsub(s, "^%s+", "")
	out = string.gsub(out, "%s+$", "")
	return out
end

-- Release asset name for a target, per the release contract.
function M.asset_name(target: string): string
	return BINARY .. "-" .. HELPER_VERSION .. "-" .. target .. ".tar.gz"
end

-- Maps `uname -s` and `uname -m` output to a release target, or nil.
function M.target_for(sysname: string, machine: string): string?
	local s = trim(sysname)
	local m = trim(machine)
	if s == "Darwin" then
		if m == "arm64" then
			return "aarch64-apple-darwin"
		end
		if m == "x86_64" then
			return "x86_64-apple-darwin"
		end
	elseif s == "Linux" then
		if m == "x86_64" then
			return "x86_64-unknown-linux-gnu"
		end
		if m == "aarch64" or m == "arm64" then
			return "aarch64-unknown-linux-gnu"
		end
	end
	return nil
end

-- Returns the digest listed for `asset`. Rejects malformed lines, names with
-- a path separator anywhere in the file, duplicate entries and missing entries.
function M.parse_sums(text: string, asset: string): (string?, string?)
	if string.find(asset, "/", 1, true) ~= nil then
		return nil, "bad asset name"
	end
	local found: string? = nil
	for line in string.gmatch(text, "[^\n]+") do
		local hex, name = string.match(line, "^(%x+)%s+%*?(.-)%s*$")
		if hex == nil or name == nil or #hex ~= 64 then
			return nil, "malformed " .. SUMS_NAME .. " line"
		end
		if string.find(name, "/", 1, true) ~= nil or string.find(name, "\\", 1, true) ~= nil then
			return nil, "unsafe filename in " .. SUMS_NAME
		end
		if name == asset then
			if found ~= nil then
				return nil, "duplicate " .. SUMS_NAME .. " entry for " .. asset
			end
			found = string.lower(hex)
		end
	end
	if found == nil then
		return nil, "no " .. SUMS_NAME .. " entry for " .. asset
	end
	return found, nil
end

-- Accepts a `tar -tzf` listing that holds exactly one member, `fff-nav-match`.
-- Returns the reason to reject, or nil.
function M.check_listing(stdout: string): string?
	local names: { string } = {}
	for line in string.gmatch(stdout, "[^\n]+") do
		table.insert(names, trim(line))
	end
	if #names ~= 1 or names[1] ~= BINARY then
		return "archive must hold exactly one " .. BINARY .. " member"
	end
	return nil
end

-- Returns the helper path, or nil when no helper is installed.
function M.path(): string?
	local h = host()
	if h == nil then
		return nil
	end
	local dev = h.plugin.dir .. DEV_SUBPATH
	if h.fs.exists(dev) then
		return dev
	end
	for _, t in TARGETS do
		local cached = h.plugin.data .. CACHE_SUBPATH .. "/" .. t .. "/" .. BINARY
		if h.fs.exists(cached) then
			return cached
		end
	end
	return nil
end

local in_flight = false
local waiters: { Callback } = {}
-- Set once an attempt fails; later ensure calls fail at once without a retry.
local failure: string? = nil

-- Test seam: clears the single-flight and failure state.
function M._reset()
	in_flight = false
	waiters = {}
	failure = nil
end

local function finish(path: string?, err: string?, cx: any?)
	in_flight = false
	if err ~= nil then
		failure = err
	end
	local list = waiters
	waiters = {}
	for _, cb in list do
		cb(path, err, cx)
	end
end

local function trimmed_detail(r: ProcessResult): string
	local first = trim(string.match(r.stderr or "", "([^\n]*)") or "")
	if first == "" then
		return ""
	end
	return ": " .. string.sub(first, 1, 160)
end

-- Base URL and curl --proto for the release assets. The override is for local
-- testing only, so it also allows plain http.
local function release_base(h: Host): (string, string)
	local override = h.getenv(RELEASE_BASE_ENV)
	if override ~= nil and override ~= "" then
		local base = string.gsub(override, "/+$", "")
		return base, "=http,https"
	end
	return RELEASE_BASE, "=https"
end

local function curl_argv(url: string, out: string, proto: string): { string }
	return {
		"curl",
		"--fail",
		"--silent",
		"--show-error",
		"--location",
		"--proto",
		proto,
		"--tlsv1.2",
		"--max-time",
		"120",
		"-o",
		out,
		url,
	}
end

-- Runs one install. Each step continues in the process callback of the one
-- before; `fail` cleans the temp dir and ends the attempt once.
local function install(h: Host)
	local finished = false
	local tmp = ""
	local asset = ""
	local tar_path = ""
	local sums_path = ""
	local final = ""
	local bin_tmp = ""

	local function fail(reason: string, cx: any?)
		if finished then
			return
		end
		finished = true
		if tmp ~= "" then
			pcall(h.fs.remove, tmp)
		end
		finish(nil, reason, cx)
	end

	local function run(argv: { string }, opts: ProcOpts, k: Cont)
		local ok, err = pcall(h.process.run, argv, opts, function(r: ProcessResult, cx: any?)
			if not finished then
				k(r, cx)
			end
		end)
		if not ok then
			fail(argv[1] .. " could not start: " .. tostring(err), nil)
		end
	end

	-- True when the process exited 0; otherwise fails the attempt.
	local function succeeded(r: ProcessResult, what: string, cx: any?): boolean
		if r.timed_out then
			fail(what .. " timed out", cx)
			return false
		end
		if r.status ~= 0 then
			fail(what .. " failed" .. trimmed_detail(r), cx)
			return false
		end
		return true
	end

	local function step_done(cx: any?)
		finished = true
		pcall(h.fs.remove, tmp)
		finish(final, nil, cx)
	end

	local function step_move(cx: any?)
		run({ "mv", "-f", bin_tmp, final }, { timeout_ms = QUICK_MS }, function(r, cx1)
			if succeeded(r, "move into cache", cx1) then
				step_done(cx1)
			end
		end)
	end

	local function step_quarantine(sys: string, cx: any?)
		if sys ~= "Darwin" then
			step_move(cx)
			return
		end
		-- Quarantine is advisory; a missing attribute is not an error.
		run({ "xattr", "-d", "com.apple.quarantine", bin_tmp }, { timeout_ms = QUICK_MS }, function(_r, cx1)
			step_move(cx1)
		end)
	end

	local function step_mode(sys: string, cx: any?)
		run({ "chmod", "0755", bin_tmp }, { timeout_ms = QUICK_MS }, function(r, cx1)
			if succeeded(r, "chmod", cx1) then
				step_quarantine(sys, cx1)
			end
		end)
	end

	-- A symlink member could point outside the cache, so reject it before the move.
	local function step_member(sys: string, cx: any?)
		run({ "test", "-L", bin_tmp }, { timeout_ms = QUICK_MS }, function(rl, cx1)
			if rl.status == 0 then
				fail("archive member is a symlink", cx1)
				return
			end
			run({ "test", "-f", bin_tmp }, { timeout_ms = QUICK_MS }, function(rf, cx2)
				if rf.status ~= 0 then
					fail("archive member is not a regular file", cx2)
					return
				end
				step_mode(sys, cx2)
			end)
		end)
	end

	local function step_extract(sys: string, cx: any?)
		run({ "tar", "-xzf", tar_path, "-C", tmp }, { timeout_ms = QUICK_MS }, function(r, cx1)
			if succeeded(r, "extract", cx1) then
				step_member(sys, cx1)
			end
		end)
	end

	local function step_listing(sys: string, cx: any?)
		run({ "tar", "-tzf", tar_path }, { timeout_ms = QUICK_MS }, function(r, cx1)
			if not succeeded(r, "tar listing", cx1) then
				return
			end
			local bad = M.check_listing(r.stdout or "")
			if bad ~= nil then
				fail(bad, cx1)
				return
			end
			step_extract(sys, cx1)
		end)
	end

	local function step_verify(sys: string, expected: string, cx: any?)
		local argv = { "sha256sum", tar_path }
		if sys == "Darwin" then
			argv = { "shasum", "-a", "256", tar_path }
		end
		run(argv, { timeout_ms = QUICK_MS }, function(r, cx1)
			if not succeeded(r, "checksum", cx1) then
				return
			end
			local got = string.match(r.stdout or "", "^(%x+)")
			if got == nil or string.lower(got) ~= expected then
				fail("checksum mismatch for " .. asset, cx1)
				return
			end
			step_listing(sys, cx1)
		end)
	end

	local function step_fetch(sys: string, target: string, cx: any?)
		asset = M.asset_name(target)
		local base, proto = release_base(h)
		local dir = h.plugin.data .. CACHE_SUBPATH .. "/" .. target
		final = dir .. "/" .. BINARY
		tmp = dir .. "/.tmp-" .. string.format("%d", math.floor(h.now()))
		local ok, err = pcall(h.fs.mkdir, tmp)
		if not ok then
			fail("could not create " .. tmp .. ": " .. tostring(err), cx)
			return
		end
		tar_path = tmp .. "/" .. asset
		sums_path = tmp .. "/" .. SUMS_NAME
		bin_tmp = tmp .. "/" .. BINARY
		run(curl_argv(base .. "/" .. asset, tar_path, proto), { timeout_ms = TRANSFER_MS }, function(r1, cx1)
			if not succeeded(r1, "tarball download", cx1) then
				return
			end
			run(curl_argv(base .. "/" .. SUMS_NAME, sums_path, proto), { timeout_ms = TRANSFER_MS }, function(r2, cx2)
				if not succeeded(r2, SUMS_NAME .. " download", cx2) then
					return
				end
				local okr, text = pcall(h.fs.read, sums_path, SUMS_MAX_BYTES)
				if not okr then
					fail("could not read " .. SUMS_NAME .. ": " .. tostring(text), cx2)
					return
				end
				local expected, perr = M.parse_sums(text, asset)
				if expected == nil then
					fail(perr or ("bad " .. SUMS_NAME), cx2)
					return
				end
				step_verify(sys, expected, cx2)
			end)
		end)
	end

	run({ "uname", "-s" }, { timeout_ms = QUICK_MS }, function(r1, cx1)
		if not succeeded(r1, "uname -s", cx1) then
			return
		end
		local sys = trim(r1.stdout or "")
		run({ "uname", "-m" }, { timeout_ms = QUICK_MS }, function(r2, cx2)
			if not succeeded(r2, "uname -m", cx2) then
				return
			end
			local machine = trim(r2.stdout or "")
			local target = M.target_for(sys, machine)
			if target == nil then
				fail("unsupported platform " .. sys .. "/" .. machine, cx2)
				return
			end
			step_fetch(sys, target, cx2)
		end)
	end)
end

-- Calls cb(path) at once when a helper is installed. Otherwise downloads it
-- (single-flight: concurrent callers share one attempt) and calls cb with the
-- new path, or with nil and the reason. A failed attempt is not retried.
function M.ensure(cb: Callback)
	local found = M.path()
	if found ~= nil then
		cb(found, nil, nil)
		return
	end
	if failure ~= nil then
		cb(nil, failure, nil)
		return
	end
	table.insert(waiters, cb)
	if in_flight then
		return
	end
	local h = host()
	if h == nil then
		finish(nil, "no tern host", nil)
		return
	end
	in_flight = true
	install(h)
end

return M
