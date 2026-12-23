--!strict
-- Turns typed query text into a git-valid branch name for `wt switch -c`. Pure: no `tern` global.

local M = {}

-- Collapses runs that git forbids. Re-runs until stable because dropping a
-- character can create a new run (e.g. "a.~.b" → "a..b").
local function collapse(s: string): string
	while true do
		local t = string.gsub(s, "%.%.+", ".")
		t = string.gsub(t, "@{", "@")
		t = string.gsub(t, "/+", "/")
		if t == s then
			return s
		end
		s = t
	end
end

-- Strips edge characters git rejects. Re-runs until stable because removing
-- ".lock" can expose a "." before it ("x.lock." → "x").
local function strip_edges(s: string): string
	while true do
		local t = string.gsub(s, "^[%-%./]+", "")
		t = string.gsub(t, "[%./]+$", "")
		t = string.gsub(t, "%.lock$", "")
		if t == s then
			return s
		end
		s = t
	end
end

-- Returns nil when nothing valid is left. Whitespace is trimmed before runs
-- become "-", so "  add thing " gives "add-thing" rather than "-add-thing-".
function M.normalize(raw: string): string?
	local s = string.match(raw, "^%s*(.-)%s*$") or ""
	s = string.gsub(s, "%s+", "-")
	-- Characters git forbids in ref names, plus control characters.
	s = string.gsub(s, "[~%^:%?%*%[\\%c]", "")
	s = strip_edges(collapse(s))
	-- A lone "@" is also rejected by git.
	if s == "" or s == "@" then
		return nil
	end
	return s
end

return M
