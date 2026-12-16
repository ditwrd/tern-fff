--!strict
-- Picker view for fff-nav. The window half owns all state. This file renders
-- the model it receives and forwards input back as events. Selectable row keys
-- are the row's index in the picker's visible list, and that index is the click
-- payload. Header and tab rows are never bound, so clicks on them do nothing.
type Seg = { text: string, hit: boolean }
type Row = {
	key: string,
	glyph: string,
	prefix: string,
	segs: { Seg },
	detail: string,
	more: boolean,
	header: boolean,
	tab: boolean,
	current: boolean,
}

local payloads: { [string]: string } = {}
local row_keys: { string } = {}

local function render_header(ui: any, rk: string, row: Row)
	ui.el(rk, "list", "li")
	ui.classes(rk, if row.tab then "fff-tab" else "fff-group")
	if row.prefix ~= "" then
		ui.el(rk .. "p", rk, "span")
		ui.classes(rk .. "p", "fff-tree")
		ui.text(rk .. "p", row.prefix)
	end
	ui.el(rk .. "n", rk, "span")
	ui.text(rk .. "n", row.segs[1].text)
	ui.el(rk .. "c", rk, "span")
	ui.classes(rk .. "c", "fff-detail")
	ui.text(rk .. "c", row.detail)
	if row.current then
		ui.el(rk .. "m", rk, "span")
		ui.classes(rk .. "m", "fff-current")
		ui.text(rk .. "m", "current")
	end
end

local function render_row(ui: any, rk: string, row: Row, selected: boolean)
	ui.el(rk, "list", "li")
	if row.more then
		ui.classes(rk, "fff-more")
	else
		payloads[rk] = row.key
		ui.classes(rk, if selected then "fff-row fff-sel" else "fff-row")
		ui.bind(rk, "click")
	end
	if row.prefix ~= "" then
		ui.el(rk .. "p", rk, "span")
		ui.classes(rk .. "p", "fff-tree")
		ui.text(rk .. "p", row.prefix)
	end
	ui.el(rk .. "g", rk, "span")
	ui.classes(rk .. "g", "fff-glyph")
	ui.text(rk .. "g", row.glyph or "")
	local lk = rk .. "l"
	ui.el(lk, rk, "span")
	ui.classes(lk, "fff-label")
	for j, seg in ipairs(row.segs) do
		local sk = rk .. "s" .. tostring(j)
		ui.el(sk, lk, "span")
		if seg.hit then
			ui.classes(sk, "fff-hit")
		end
		ui.text(sk, seg.text or "")
	end
	if (row.detail or "") ~= "" then
		ui.el(rk .. "d", rk, "span")
		ui.classes(rk .. "d", "fff-detail")
		ui.text(rk .. "d", row.detail)
	end
end

local function sync(ui: any, model: any)
	ui.field("q", model.query or "")
	for _, k in row_keys do
		ui.remove(k)
	end
	row_keys = {}
	payloads = {}
	local rows: { Row } = model.rows or {}
	for i, row in rows do
		local rk = "r" .. row.key
		table.insert(row_keys, rk)
		if row.header or row.tab then
			render_header(ui, rk, row)
		else
			render_row(ui, rk, row, i == model.selected)
		end
	end
end

return {
	mount = function(ui: any, model: any)
		row_keys = {}
		payloads = {}
		ui.el("root", "", "section")
		ui.classes("root", "fff-root")
		ui.el("card", "root", "div")
		ui.classes("card", "fff-card")
		ui.el("q", "card", "input")
		ui.classes("q", "fff-input")
		ui.attr("q", "placeholder", "terminal name, /cwd, @session, !program")
		ui.bind("q", "input")
		ui.shortcut("q", "up", "up")
		ui.shortcut("q", "down", "down")
		ui.shortcut("q", "enter", "activate")
		ui.shortcut("q", "ctrl+b", "ctrlb", { label = "Pin/unpin selected terminal", category = "fff-nav" })
		ui.el("list", "card", "ul")
		ui.classes("list", "fff-list")
		sync(ui, model)
		ui.after(0, function(u: any)
			u.focus("q")
		end, "q")
	end,
	update = function(ui: any, model: any)
		sync(ui, model)
	end,
	event = function(ui: any, ev: any)
		if ev.ev == "input" then
			ui.send("q", "input", ev.value)
		elseif ev.ev == "shortcut" then
			ui.send("q", "shortcut", ev.value)
		elseif ev.ev == "click" then
			ui.send(ev.key, "click", payloads[ev.key] or "")
		end
	end,
}
