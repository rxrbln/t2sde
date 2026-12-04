-- --- T2-COPYRIGHT-BEGIN ---
-- t2/scripts/config-dialog.lua
-- Copyright (C) 2026 The T2 SDE Project
-- SPDX-License-Identifier: GPL-2.0
-- --- T2-COPYRIGHT-END ---
--
-- Flat terminal dialogs for scripts/Config in plain Lua, registered as the
-- bash functions tui_menu, tui_radiolist, tui_inputbox, tui_textbox and
-- tui_yesno. The result is returned in $tui_result, the return code is 0 for
-- ok/select, 1 for exit/cancel/no and 2 for help.

local ESC = "\27"
local tin, tout
local buf = {}

local function lc(v) return (os.getenv(v) or ""):lower() end
local UTF8 = (lc("LC_ALL") .. lc("LC_CTYPE") .. lc("LANG")):find("utf%-?8") ~= nil
-- the Linux console has 16 colors and a small font
local LINUX = os.getenv("TERM") == "linux"

local G = UTF8 and {
	rule = "─", track = "│", thumb = "┃", dots = "…", more = "›",
	on = "✓", off = "·", radio_on = "●", radio_off = "○",
	sep = "  ", enter = "⏎", updown = "↑↓", pan = "←→",
} or {
	rule = "-", track = "|", thumb = "#", dots = ">", more = ">",
	on = "*", off = "-", radio_on = "*", radio_off = "o",
	sep = "  ", enter = "Enter", updown = "Up/Down", pan = "Left/Right",
}
if LINUX then
	G.thumb, G.dots, G.more, G.on = "█", ">", "»", "√"
	G.radio_on, G.radio_off, G.enter = "*", "o", "Enter"
end

-- SGR attributes: 256 colors, or the 16 color fallback for the Linux console
local A = LINUX and {
	text = "0", dim = "0;37", strong = "0;1;37", accent = "0;1;36",
	brand = "0;1;36", rule = "0;34", on = "0;1;32", off = "0;34",
	value = "0;36", fixed = "0;37", sel = "0;1;37;44", selon = "0;1;32;44",
	selval = "0;1;37;44", hot = "4", btn = "0;1;37;44", btnoff = "0;37",
	panel = "0;37;40", ptitle = "0;1;36;40", field = "0;1;37;44",
	track = "0;34", thumb = "0;36",
} or {
	text = "0", dim = "0;38;5;245", strong = "0;1", accent = "0;1;38;5;39",
	brand = "0;1;38;5;39", rule = "0;38;5;238", on = "0;1;38;5;78",
	off = "0;38;5;240", value = "0;38;5;75", fixed = "0;38;5;245",
	sel = "0;1;38;5;231;48;5;25", selon = "0;1;38;5;157;48;5;25",
	selval = "0;38;5;195;48;5;25", hot = "4",
	btn = "0;1;38;5;231;48;5;25", btnoff = "0;38;5;250;48;5;237",
	panel = "0;38;5;252;48;5;236", ptitle = "0;1;38;5;39;48;5;236",
	field = "0;38;5;231;48;5;239", track = "0;38;5;237", thumb = "0;38;5;244",
}

local function S(a) return ESC .. "[" .. a .. "m" end
local function w(...)
	for i = 1, select("#", ...) do buf[#buf + 1] = select(i, ...) end
end
local function at(r, c) w(ESC, "[", r, ";", c, "H") end
local function flush()
	tout:write(table.concat(buf))
	tout:flush()
	buf = {}
end

-- UTF-8 aware string helpers, one column per character
local function chars(s)
	local t = {}
	for ch in s:gmatch("[%z\1-\127\192-\255][\128-\191]*") do t[#t + 1] = ch end
	return t
end
local function ulen(s) return #(s:gsub("[\128-\191]", "")) end
local function fit(s, n)
	if n <= 0 then return "" end
	local len = ulen(s)
	if len > n then
		return table.concat(chars(s), "", 1, n - 1) .. G.dots
	end
	return s .. (" "):rep(n - len)
end
local function usub(s, i, n)
	local t = chars(s)
	return table.concat(t, "", i, math.min(#t, i + n - 1))
end
local function expand_tabs(s)
	return (s:gsub("([^\t]*)\t", function(pre)
		return pre .. (" "):rep(8 - ulen(pre) % 8)
	end))
end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function wrap(text, width)
	local lines = {}
	for para in (text .. "\n"):gmatch("(.-)\n") do
		local line = ""
		for word in para:gmatch("%S+") do
			if line == "" then line = word
			elseif ulen(line) + 1 + ulen(word) <= width then
				line = line .. " " .. word
			else
				lines[#lines + 1] = line
				line = word
			end
		end
		lines[#lines + 1] = line
	end
	return lines
end

-- terminal handling

local function stty(args)
	os.execute("stty " .. args .. " < /dev/tty 2> /dev/null")
end

-- the luabash Lua has no io.popen, let bash capture the output; bash.call
-- expands the words once, so the command substitution is escaped
local function stty_read(args)
	bash.call("eval", "tui_out=\\$(stty " .. args .. " < /dev/tty 2> /dev/null)")
	return bash.getVariable("tui_out") or ""
end

local function termsize()
	local r, c = stty_read("size"):match("(%d+) (%d+)")
	r, c = tonumber(r) or 24, tonumber(c) or 80
	return math.max(r, 12), math.max(c, 50)
end

local saved_stty
local function tui_begin()
	tin = assert(io.open("/dev/tty", "rb"))
	tin:setvbuf("no")
	tout = assert(io.open("/dev/tty", "wb"))
	saved_stty = stty_read("-g")
	stty("-icanon -echo -isig -ixon min 1 time 0")
	-- hide the cursor, SGR mouse reporting
	w(ESC, "[?25l", ESC, "[?1000h", ESC, "[?1006h")
	flush()
end

local function tui_end()
	w(S("0"), ESC, "[?1006l", ESC, "[?1000l", ESC, "[?25h")
	flush()
	if saved_stty ~= "" then stty(saved_stty) end
	tin:close()
	tout:close()
end

local keymap = {
	["[A"] = "up", ["[B"] = "down", ["[C"] = "right", ["[D"] = "left",
	["OA"] = "up", ["OB"] = "down", ["OC"] = "right", ["OD"] = "left",
	["[H"] = "home", ["[1~"] = "home", ["[7~"] = "home", ["OH"] = "home",
	["[F"] = "end", ["[4~"] = "end", ["[8~"] = "end", ["OF"] = "end",
	["[5~"] = "pgup", ["[6~"] = "pgdn", ["[3~"] = "del",
	["OP"] = "help", ["[11~"] = "help", ["[[A"] = "help", ["[Z"] = "btab",
}
local ctrlmap = {
	["\r"] = "enter", ["\n"] = "enter", ["\t"] = "tab", ["\127"] = "bs",
	["\8"] = "bs", ["\3"] = "esc", ["\12"] = "redraw", ["\1"] = "home",
	["\5"] = "end", ["\21"] = "kill", ["\11"] = "killend", ["\2"] = "left",
	["\6"] = "right", ["\14"] = "down", ["\16"] = "up", ["\4"] = "del",
}

-- returns a key name or a printable character, mouse events as a table
local function readkey()
	local c = tin:read(1)
	if not c then return "esc" end
	if c == ESC then
		-- tell a lone ESC from escape sequences with a short timeout
		stty("min 0 time 1")
		local seq = tin:read(1)
		if seq == "[" or seq == "O" then
			repeat
				local ch = tin:read(1)
				if not ch then break end
				seq = seq .. ch
			-- the Linux console F1 is ESC [ [ A
			until seq:sub(1, 1) == "O" or seq ~= "[[" and ch:match("[@-~]")
		end
		stty("min 1 time 0")
		if not seq then return "esc" end
		local b, x, y, m = seq:match("^%[<(%d+);(%d+);(%d+)([Mm])$")
		if b then
			return { b = tonumber(b), x = tonumber(x), y = tonumber(y),
				 release = m == "m" }
		end
		return keymap[seq] or "unknown"
	end
	if ctrlmap[c] then return ctrlmap[c] end
	local n = c:byte()
	if n < 32 then return "unknown" end
	local more = n >= 240 and 3 or n >= 224 and 2 or n >= 192 and 1 or 0
	for i = 1, more do c = c .. (tin:read(1) or "") end
	return c
end

local function click(k) return type(k) == "table" and k.b == 0 and not k.release end
local function wheel(k) return type(k) == "table" and (k.b == 64 or k.b == 65) end

-- page layout: header, rule, heading, content, rule, hints and buttons

local function clear() w(S("0"), ESC, "[H", ESC, "[2J") end

local function header(W, backtitle)
	-- "T2 26-svn Configuration - default  [ 1234 active packages ]"
	local left, count = (backtitle or ""):match("^(.-)%s*%[%s*(%d+) active packages%s*%]")
	left = trim(left or backtitle or "")
	local right = count and count .. " active packages" or ""
	local brand, rest = left:match("^(T2 %S+)%s*(.*)$")
	at(1, 3)
	if brand then
		w(S(A.brand), brand, S(A.dim), "  ", fit(rest, W - 8 - ulen(brand) - ulen(right)))
	else
		w(S(A.strong), fit(left, W - 6 - ulen(right)))
	end
	at(1, W - 1 - ulen(right))
	w(S(A.dim), right)
	at(2, 1)
	w(S(A.rule), G.rule:rep(W))
end

local function heading(W, title, text)
	at(4, 3)
	w(S(A.strong), fit(title or "", W - 4))
	if text and text ~= "" then
		at(5, 3)
		w(S(A.dim), fit(text, W - 4))
	end
end

-- flat buttons right aligned to column right in row r,
-- returns their column ranges and the free space left of them
local function buttons(r, right, labels, focus, attr)
	local pos, c = {}, right + 1
	for i = #labels, 1, -1 do
		c = c - ulen(labels[i]) - 4
		pos[i] = { c, c + ulen(labels[i]) + 3 }
		c = c - 1
	end
	for i, b in ipairs(labels) do
		at(r, pos[i][1])
		w(S(i == focus and A.btn or (attr or A.btnoff)), "  ", b, "  ")
	end
	w(S("0"))
	return pos, c
end

local function footer(H, W, hint, labels, focus)
	at(H - 2, 1)
	w(S(A.rule), G.rule:rep(W))
	local pos, c = buttons(H - 1, W - 2, labels, focus)
	at(H - 1, 3)
	w(S(A.dim), fit(hint, c - 3), S("0"))
	return pos
end

local function hit(pos, x)
	for i, p in ipairs(pos) do
		if x >= p[1] and x <= p[2] then return i end
	end
end

local function scrollbar(top, rows, n, r0, col)
	if n <= rows then return end
	local size = math.max(1, math.floor(rows * rows / n))
	local pos = math.floor((rows - size) * (top - 1) / (n - rows) + 0.5)
	for i = 0, rows - 1 do
		at(r0 + i, col)
		if i >= pos and i < pos + size then
			w(S(A.thumb), G.thumb)
		else
			w(S(A.track), G.track)
		end
	end
	w(S("0"))
end

-- generic scrolling list of items, used by the menu and the radiolist
--   items: { tag, text, sel (selectable) }; render(item, selected, width)

local function run_list(o)
	local items, n = o.items, #o.items
	local cur, top = o.cur, o.top or 1
	local focus, search = 1, nil
	local H, W, rows, lt, pos

	local function selectable(i) return items[i] and items[i].sel end
	local function find(i, d)
		while i >= 1 and i <= n do
			if selectable(i) then return i end
			i = i + d
		end
	end
	local function move(d)
		local i = math.max(1, math.min(n, cur + d))
		cur = find(i, d > 0 and 1 or -1) or find(i, d > 0 and -1 or 1) or cur
	end
	local function visible()
		if cur < top then top = cur end
		if cur > top + rows - 1 then top = cur - rows + 1 end
		-- show the headings above the first and the end below the last
		if cur == find(1, 1) then top = 1 end
		if cur == find(n, -1) then top = n - rows + 1 end
		top = math.max(1, math.min(top, n - rows + 1))
	end
	local function search_next(from, d)
		local pat = search:lower()
		for k = 0, n - 1 do
			local i = (from + d * k - 1) % n + 1
			if selectable(i) and items[i].text:lower():find(pat, 1, true) then
				cur = i
				return
			end
		end
	end
	local function done(b)
		o.top = top
		return o.action(b, items[cur])
	end

	cur = find(cur or 1, 1) or find(n, -1) or 1
	H, W = termsize()
	if not o.top then top = cur - math.floor((H - 9) / 2) end

	while true do
		lt = (o.text and o.text ~= "") and 7 or 6
		rows = H - 3 - lt
		visible()

		clear()
		header(W, o.backtitle)
		heading(W, o.title, o.text)
		local width = W - 6
		for r = 0, rows - 1 do
			local i = top + r
			if items[i] then
				at(lt + r, 2)
				w(o.render(items[i], i == cur, width), S("0"))
			end
		end
		scrollbar(top, rows, n, lt, W - 1)
		local hint = o.hint
		if search then
			hint = "Search: " .. search .. "_" .. G.sep .. G.enter .. " next" .. G.sep .. "Esc done"
		end
		pos = footer(H, W, hint, o.buttons, focus)
		flush()

		local k = readkey()
		if search then
			if k == "esc" or k == "redraw" then search = nil
			elseif k == "enter" or k == "down" then search_next(cur + 1, 1)
			elseif k == "up" then search_next(cur - 1, -1)
			elseif k == "bs" then
				local t = chars(search)
				t[#t] = nil
				search = table.concat(t)
			elseif type(k) == "string" and ulen(k) == 1 then
				search = search .. k
				search_next(cur, 1)
			end
		elseif wheel(k) then
			top = math.max(1, math.min(top + (k.b == 64 and -3 or 3), n - rows + 1))
			if cur < top then move(top - cur)
			elseif cur > top + rows - 1 then move(top + rows - 1 - cur) end
		elseif click(k) then
			local i = top + k.y - lt
			if k.y == H - 1 and hit(pos, k.x) then
				return done(hit(pos, k.x))
			elseif k.y >= lt and k.y < lt + rows and selectable(i) then
				-- the 2nd click on the selected item activates it
				if i == cur then return done(1) end
				cur = i
			end
		elseif type(k) == "table" then
		elseif k == "up" or k == "-" then move(-1)
		elseif k == "down" or k == "+" then move(1)
		elseif k == "pgup" then move(-rows)
		elseif k == "pgdn" then move(rows)
		elseif k == "home" then cur = find(1, 1) or cur
		elseif k == "end" then cur = find(n, -1) or cur
		elseif k == "tab" or k == "right" then focus = focus % #o.buttons + 1
		elseif k == "btab" or k == "left" then focus = (focus - 2) % #o.buttons + 1
		elseif k == "redraw" then H, W = termsize()
		elseif k == "enter" then return done(focus)
		elseif k == " " then return done(1)
		elseif k == "esc" or k == "bs" then return done(o.cancel)
		elseif (k == "?" or k == "help") and o.help then return done(o.help)
		elseif k == "/" then search = ""
		elseif type(k) == "string" and k:match("^%a$") then
			-- hotkeys: the first letter of the item labels
			k = k:lower()
			for d = 1, n do
				local i = (cur + d - 1) % n + 1
				if selectable(i) and items[i].hot == k then
					cur = i
					break
				end
			end
		end
	end
end

-- menu items: "<spacer><indicator><padding> <label>", e.g. "  [*]  Foo",
-- "(auto )  Bar", "===> Sub menu"; the indicators are drawn as a column
local function parse_item(it)
	local pre, rest = it.text:match("^([%s|]*)(.*)$")
	local ind, kind, disp
	if rest:match("^===>") or rest:match("^%-%->") then
		ind = rest:match("^(%S+)")
		kind, disp = "more", (" "):rep(#ind - 1) .. G.more
	elseif rest:match("^%[[ *]%]") then
		ind = rest:sub(1, 3)
		kind = ind == "[*]" and "on" or "off"
		disp = " " .. (kind == "on" and G.on or G.off) .. " "
	elseif rest:match("^=[ *]=") then
		ind = rest:sub(1, 3)
		kind, disp = "fixed", " " .. (ind == "=*=" and G.on or G.off) .. " "
	elseif rest:match("^%(.-%)") then
		ind = rest:match("^(%(.-%))")
		kind, disp = "value", " " .. ind:sub(2, -2) .. " "
	elseif rest:match("^=.-=") then
		ind = rest:match("^(=.-=)")
		kind, disp = "fixed", " " .. ind:sub(2, -2) .. " "
	elseif rest:match("^%d%d%d:") then
		ind = rest:match("^(%d%d%d:)")
		kind, disp = "fixed", ind
	end
	ind = ind or ""
	it.pre, it.kind, it.disp = pre:gsub("|", " "), kind, disp or ""
	it.label = rest:sub(#ind + 1)
	it.hot = it.label:match("%a")
	it.hot = it.hot and it.hot:lower()
end

local function render_menu(it, selected, width)
	if not it.sel then
		-- section headings, "- Foo" from the config.in comments
		local t = trim(it.text)
		if t == "" then return "" end
		local h = t:match("^%- (.*)$")
		if h then
			local pre = it.text:match("^([%s|]*)"):gsub("|", " ")
			return " " .. S(A.accent) .. fit(pre .. h, width)
		end
		return " " .. S(A.dim) .. fit(it.text, width)
	end
	local base = selected and A.sel or A.text
	local ia = selected and (it.kind == "on" and A.selon or A.selval)
		or ({ on = A.on, off = A.off, value = A.value, fixed = A.fixed, more = A.accent })[it.kind]
		or A.text
	local s = S(base) .. " " .. it.pre
	if it.disp ~= "" then s = s .. S(ia) .. it.disp .. S(base) end
	local label = it.label
	local room = width - ulen(it.pre) - ulen(it.disp)
	local i = it.hot and label:lower():find(it.hot, 1, true)
	if i and ulen(label) <= room then
		s = s .. label:sub(1, i - 1) .. S(base .. ";" .. A.hot) .. label:sub(i, i)
			.. S(base) .. fit(label:sub(i + 1), room - ulen(label:sub(1, i)))
	else
		s = s .. fit(label, room)
	end
	return s .. " "
end

-- the scroll position of each (sub)menu survives the Config cycles
local function scrollfile()
	local dir = bash.getVariable("cfgtmpdir")
	return dir and dir ~= "" and dir .. "/tui.scroll"
end

local function scroll_load()
	local t, f = {}, scrollfile()
	local sf = f and io.open(f)
	if sf then
		for line in sf:lines() do
			local k, v = line:match("^(%S+) (%d+)$")
			if k then t[k] = tonumber(v) end
		end
		sf:close()
	end
	return t
end

local function scroll_save(t)
	local f = scrollfile()
	local sf = f and io.open(f, "w")
	if not sf then return end
	for k, v in pairs(t) do sf:write(k, " ", v, "\n") end
	sf:close()
end

local menu_hint = G.updown .. " move" .. G.sep .. G.enter .. " select" .. G.sep
	.. "? help" .. G.sep .. "/ search" .. G.sep .. "Esc back"

-- tui_menu title backtitle text default tag1 item1 ...
function tui_menu(title, backtitle, text, default, ...)
	local args, items, cur = { ... }, {}, 1
	for i = 1, #args - 1, 2 do
		local it = { tag = args[i], text = args[i + 1] }
		it.sel = not it.tag:match("^COMMENT_")
		if it.sel then parse_item(it) end
		items[#items + 1] = it
		if it.tag == default then cur = #items end
	end

	local scroll, menu = scroll_load(), bash.getVariable("menu_current") or "0"
	local o = {
		title = title, backtitle = backtitle, text = text,
		items = items, cur = cur, top = scroll[menu],
		buttons = { "Select", "Exit", "Help" }, cancel = 2, help = 3,
		hint = menu_hint, render = render_menu,
		action = function(b, it)
			bash.setVariable("tui_result", it and it.tag or "")
			return ({ 0, 1, 2 })[b]
		end,
	}
	tui_begin()
	local ret = run_list(o)
	tui_end()
	scroll[menu] = o.top
	scroll_save(scroll)
	return ret
end

-- tui_radiolist title backtitle text tag1 item1 ON|OFF ...
function tui_radiolist(title, backtitle, text, ...)
	local args, items, cur = { ... }, {}, 1
	for i = 1, #args - 2, 3 do
		items[#items + 1] = { tag = args[i], text = args[i + 1],
				      on = args[i + 2] == "ON", sel = true }
		if items[#items].on then cur = #items end
	end

	tui_begin()
	local ret = run_list {
		title = title, backtitle = backtitle, text = text,
		items = items, cur = cur,
		buttons = { "Select", "Cancel" }, cancel = 2,
		hint = G.updown .. " move" .. G.sep .. G.enter .. " select" .. G.sep
			.. "/ search" .. G.sep .. "Esc cancel",
		render = function(it, selected, width)
			local base = selected and A.sel or A.text
			local ia = selected and A.selon or (it.on and A.on or A.off)
			return S(base) .. "  " .. S(ia) .. (it.on and G.radio_on or G.radio_off)
				.. S(base) .. "  " .. fit(it.text, width - 4) .. " "
		end,
		action = function(b, it)
			if b ~= 1 then return 1 end
			bash.setVariable("tui_result", it.tag)
			return 0
		end,
	}
	tui_end()
	return ret
end

-- flat panel centered over the current screen content
local function panel(H, W, title, lines, extra)
	local width = 0
	for _, l in ipairs(lines) do width = math.max(width, ulen(l)) end
	width = math.min(W - 4, math.max(width, ulen(title), 44) + 6)
	local height = #lines + extra + 4
	local t = math.floor((H - height) / 2) + 1
	local l = math.floor((W - width) / 2) + 1
	for r = t, t + height - 1 do
		at(r, l)
		w(S(A.panel), (" "):rep(width))
	end
	at(t + 1, l + 3)
	w(S(A.ptitle), fit(title, width - 6))
	for i, line in ipairs(lines) do
		at(t + 2 + i, l + 3)
		w(S(A.panel), fit(line, width - 6))
	end
	w(S("0"))
	return t, l, width, height
end

-- tui_inputbox title backtitle text [init]
function tui_inputbox(title, backtitle, text, init)
	local val = chars(init or "")
	local cur, off, focus = #val, 0, 0	-- focus 0 is the input field
	local H, W = termsize()

	tui_begin()
	local ret
	while not ret do
		local lines = wrap(text or "", math.min(W - 10, 70))
		local t, l, width, height = panel(H, W, title, lines, 4)
		local fw = width - 6
		if cur < off then off = cur end
		if cur > off + fw - 2 then off = cur - fw + 2 end
		local fr = t + #lines + 4
		at(fr, l + 3)
		w(S(A.field), " ", fit(table.concat(val, "", off + 1, math.min(#val, off + fw - 2)), fw - 2), " ")
		local br = t + height - 2
		local pos = buttons(br, l + width - 4, { "OK", "Cancel" }, focus, A.btnoff)
		at(H, 3)
		w(S(A.dim), fit(G.enter .. " ok" .. G.sep .. "Esc cancel" .. G.sep .. "Tab focus"
			.. G.sep .. "Ctrl-U clear", W - 4), S("0"))
		if focus == 0 then
			at(fr, l + 4 + cur - off)
			w(ESC, "[?25h")
		else
			w(ESC, "[?25l")
		end
		flush()

		local k = readkey()
		if click(k) then
			local b = k.y == br and hit(pos, k.x)
			if b then ret = b - 1 end
			if k.y == fr then focus = 0 end
		elseif type(k) == "table" then
		elseif k == "enter" then ret = focus == 2 and 1 or 0
		elseif k == "esc" then ret = 1
		elseif k == "tab" then focus = (focus + 1) % 3
		elseif k == "btab" then focus = (focus + 2) % 3
		elseif k == "redraw" then H, W = termsize()
		elseif focus ~= 0 then
			if k == "left" or k == "right" then focus = 3 - focus end
		elseif k == "left" then cur = math.max(0, cur - 1)
		elseif k == "right" then cur = math.min(#val, cur + 1)
		elseif k == "home" then cur = 0
		elseif k == "end" then cur = #val
		elseif k == "bs" then
			if cur > 0 then table.remove(val, cur); cur = cur - 1 end
		elseif k == "del" then
			if cur < #val then table.remove(val, cur + 1) end
		elseif k == "kill" then val, cur = {}, 0
		elseif k == "killend" then
			for i = #val, cur + 1, -1 do val[i] = nil end
		elseif type(k) == "string" and ulen(k) == 1 then
			cur = cur + 1
			table.insert(val, cur, k)
		end
	end
	tui_end()
	if ret == 0 then bash.setVariable("tui_result", table.concat(val)) end
	return ret
end

-- tui_yesno title backtitle text
function tui_yesno(title, backtitle, text)
	local focus, ret = 1, nil
	local H, W = termsize()

	tui_begin()
	while not ret do
		local lines = wrap(text or "", math.min(W - 10, 70))
		local t, l, width, height = panel(H, W, title, lines, 2)
		local br = t + height - 2
		local pos = buttons(br, l + width - 4, { "Yes", "No" }, focus, A.btnoff)
		at(H, 3)
		w(S(A.dim), fit("y/n" .. G.sep .. G.enter .. " select" .. G.sep .. "Esc no", W - 4), S("0"))
		flush()

		local k = readkey()
		if click(k) then
			local b = k.y == br and hit(pos, k.x)
			if b then ret = b - 1 end
		elseif type(k) == "table" then
		elseif k == "enter" then ret = focus - 1
		elseif k == "y" or k == "Y" then ret = 0
		elseif k == "n" or k == "N" or k == "esc" then ret = 1
		elseif k == "tab" or k == "btab" or k == "left" or k == "right" then focus = 3 - focus
		elseif k == "redraw" then H, W = termsize()
		end
	end
	tui_end()
	return ret
end

-- tui_textbox title backtitle file
function tui_textbox(title, backtitle, file)
	local lines = {}
	local f = io.open(file)
	if f then
		for line in f:lines() do lines[#lines + 1] = expand_tabs(line) end
		f:close()
	else
		lines[1] = "Can not open " .. file
	end
	local maxw = 0
	for _, l in ipairs(lines) do maxw = math.max(maxw, ulen(l)) end

	local top, left = 1, 1
	local H, W = termsize()

	tui_begin()
	while true do
		local rows, cols, n = H - 9, W - 7, #lines
		top = math.max(1, math.min(top, n - rows + 1))
		left = math.max(1, math.min(left, maxw - cols + 1))

		clear()
		header(W, backtitle)
		heading(W, title)
		for r = 0, rows - 1 do
			local line = lines[top + r]
			if line then
				at(6 + r, 3)
				w(S(A.text), fit(usub(line, left, cols), cols))
			end
		end
		scrollbar(top, rows, n, 6, W - 1)
		local pct = n <= rows and 100 or math.floor((top + rows - 1) * 100 / n)
		local pos = footer(H, W, string.format("%s scroll%s%s pan%sEsc exit%s%d%%",
			G.updown, G.sep, G.pan, G.sep, G.sep, pct), { "Exit" }, 1)
		flush()

		local k = readkey()
		if wheel(k) then top = top + (k.b == 64 and -3 or 3)
		elseif click(k) then
			if k.y == H - 1 and hit(pos, k.x) then break end
		elseif type(k) == "table" then
		elseif k == "up" or k == "k" then top = top - 1
		elseif k == "down" or k == "j" then top = top + 1
		elseif k == "pgup" or k == "b" then top = top - rows
		elseif k == "pgdn" or k == " " then top = top + rows
		elseif k == "home" or k == "g" then top = 1
		elseif k == "end" or k == "G" then top = n
		elseif k == "left" then left = left - 8
		elseif k == "right" then left = left + 8
		elseif k == "redraw" then H, W = termsize()
		elseif k == "esc" or k == "q" or k == "enter" then break
		end
	end
	tui_end()
	return 0
end

-- bash.register passes $@ unquoted, the items contain spaces; the quotes
-- and $ are escaped for the word expansion of bash.call
for _, f in ipairs { "tui_menu", "tui_radiolist", "tui_inputbox", "tui_textbox", "tui_yesno" } do
	bash.call("eval", f .. '() { luabash call ' .. f .. ' \\"\\$@\\"; }')
end
