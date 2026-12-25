-- Merge conflicts: opening a file that has some (`jj resolve`, or any other way) shows its versions side by side,
-- what each deletes in red and adds in green, and below them the file itself: the result, which is what gets saved.
-- Picking a version writes it into the result, and picking again replaces it.
-- A conflict of 3 or more versions has no single original to compare them to: the lines they don't all have are
-- marked instead, and versions that are the same are shown once.
-- Reads the markers jj writes because of `conflict-marker-style` in dot_config/jj/.config.toml: git's, and for 3 or
-- more versions, which git's can't hold, jj's own "snapshot" ones
local M = {}
local ns = vim.api.nvim_create_namespace("conflicts")
local states = {} -- by result buffer: { conflicts, panes = { {buf, win}, … }, win }

local function get(buf, from, to)
  return vim.api.nvim_buf_get_lines(buf, from, to, false)
end

local function letter(i)
  return string.char(64 + i)
end

-- jj writes: <change> <commit> "<title>" (<role>)
local function title(marker)
  return marker:match('"(.*)"') or vim.trim((marker:gsub("^[<>+]+", "")))
end

-- which base lines a version deletes, and the lines it adds after each base line (0: before the first)
local function changes(base, side, many)
  local function join(lines)
    return #lines > 0 and table.concat(lines, "\n") .. "\n" or ""
  end
  local removed, added, n_added = {}, {}, 0
  for _, hunk in ipairs(vim.text.diff(join(base), join(side), { result_type = "indices" })) do
    local base_at, n_base, side_at, n_side = unpack(hunk)
    for i = base_at, base_at + n_base - 1 do
      removed[i] = true
    end
    added[n_base > 0 and base_at + n_base - 1 or base_at] = vim.list_slice(side, side_at, side_at + n_side - 1)
    n_added = n_added + n_side
  end
  local n_removed = vim.tbl_count(removed)
  if many then
    local plural = n_added == 1 and "1 line" or n_added .. " lines"
    return { removed = {}, added = added, summary = plural .. (many > 2 and " not in every version" or " only here") }
  end
  local parts = {}
  for _, p in ipairs({ { "deletes", n_removed }, { "adds", n_added } }) do
    if p[2] > 0 then
      table.insert(parts, ("%s %d line%s"):format(p[1], p[2], p[2] > 1 and "s" or ""))
    end
  end
  return { removed = removed, added = added, summary = table.concat(parts, ", ") }
end

-- the lines every version has, in order
local function common(versions)
  local shared = versions[1].lines
  for i = 2, #versions do
    local removed = changes(shared, versions[i].lines).removed
    local kept = {}
    for n, line in ipairs(shared) do
      if not removed[n] then
        table.insert(kept, line)
      end
    end
    shared = kept
  end
  return shared
end

-- a conflict marker's character and length
local function marker(line)
  local char = line:match("^[<|=>+-]")
  local run = char and line:match("^" .. vim.pesc(char) .. "+")
  local after = run and line:sub(#run + 1, #run + 1)
  if run and #run >= 7 and (after == "" or after == " ") then
    return char, #run
  end
end

-- every conflict in `lines`: its 0-based rows (`to` excluded), its text, its versions and what to compare them to
local function parse(lines)
  local found, c, part = {}, nil, nil
  for i, line in ipairs(lines) do
    local char, length = marker(line)
    if char == "<" then
      c = { from = i - 1, length = length, versions = {}, base = {} }
      part = {}
      c.first = line
    elseif not c or length ~= c.length then -- jj makes markers longer than any lookalike in the file
      if c then
        table.insert(part, line)
      end
    elseif char == "+" then
      part = {}
      table.insert(c.versions, { name = title(line), lines = part })
      c.snapshot = true
    elseif char == "-" and c.snapshot then
      part = {}
      table.insert(c.base, part)
    elseif char == "|" and not c.snapshot then
      table.insert(c.versions, { name = title(c.first), lines = part })
      part = {}
      table.insert(c.base, part)
    elseif char == "=" and not c.snapshot then
      if #c.versions == 0 then
        table.insert(c.versions, { name = title(c.first), lines = part })
      end
      part = {}
      table.insert(c.versions, { name = "", lines = part })
    elseif char == ">" then
      if not c.snapshot and #c.versions == 2 then
        c.versions[2].name = title(line)
      end
      c.to = i
      c.text = table.concat(lines, "\n", c.from + 1, c.to)
      if #c.versions > 1 then
        table.insert(found, c)
      end
      c = nil
    else
      table.insert(part, line)
    end
  end
  for _, conflict in ipairs(found) do
    local different = {}
    for _, version in ipairs(conflict.versions) do
      local same = vim.iter(different):find(function(v)
        return vim.deep_equal(v.lines, version.lines)
      end)
      if same then
        same.name = same.name .. "  = same as: " .. version.name
      else
        table.insert(different, version)
      end
    end
    conflict.many = #conflict.versions > 2
    conflict.versions = different
    conflict.base = conflict.many and common(different) or conflict.base[1] or {}
    conflict.all = vim.iter(different):fold({}, function(all, v)
      return vim.list_extend(all, v.lines)
    end)
  end
  return found
end

-- where conflict `c` is in the result now, and what it was decided to: a version's number, "all", "edited", or nil when
-- it still has to be
local function region(buf, c)
  local mark = vim.api.nvim_buf_get_extmark_by_id(buf, ns, c.mark, { details = true })
  local from, to = mark[1], math.max(mark[3].end_row, mark[1])
  local lines = get(buf, from, to)
  local text = table.concat(lines, "\n")
  if text == c.text then
    return from, to, nil
  end
  for i, version in ipairs(c.versions) do
    if text == table.concat(version.lines, "\n") then
      return from, to, i
    end
  end
  if text == table.concat(c.all, "\n") then
    return from, to, "all"
  end
  return from, to, "edited"
end

local function set_mark(buf, c, from, to)
  c.mark = vim.api.nvim_buf_set_extmark(buf, ns, from, 0, {
    id = c.mark,
    end_row = to,
    right_gravity = false,
    end_right_gravity = true,
  })
end

local function draw(buf)
  local state = states[buf]
  local deco = vim.api.nvim_create_namespace("conflicts_drawn")
  local dark = vim.o.background == "dark"
  for name, bg in pairs({
    ConflictRemoved = dark and "#552626" or "#f4c8c8",
    ConflictAdded = dark and "#2f5a34" or "#b8e4b8",
    ConflictKept = dark and "#26332a" or "#e4f2e4",
    ConflictDiffers = dark and "#2d4663" or "#bcd6f2",
    ConflictTodo = dark and "#6b5300" or "#f0dc90",
  }) do
    vim.api.nvim_set_hl(0, name, { bg = bg, default = true })
  end
  local function highlight(b, row, group)
    vim.api.nvim_buf_set_extmark(b, deco, row, 0, { end_row = row + 1, hl_group = group, hl_eol = true })
  end

  -- the result: undecided conflicts are one line, their markers hidden
  vim.api.nvim_buf_clear_namespace(buf, deco, 0, -1)
  local left, choices = 0, {}
  for i, c in ipairs(state.conflicts) do
    local from, to, choice = region(buf, c)
    choices[i] = choice
    if not choice then
      left = left + 1
      local text = ("  >> conflict %d of %d, not decided yet: keep a version above <<"):format(i, #state.conflicts)
      vim.api.nvim_buf_set_extmark(buf, deco, from, 0, {
        virt_text = { { text .. (" "):rep(vim.o.columns), "ConflictTodo" } },
        virt_text_win_col = 0,
      })
      vim.api.nvim_buf_set_extmark(buf, deco, from + 1, 0, { end_row = to - 1, conceal_lines = "" })
    elseif from == to then
      local last = vim.api.nvim_buf_line_count(buf) - 1
      vim.api.nvim_buf_set_extmark(buf, deco, math.min(from, last), 0, {
        virt_lines = { { { "  (these lines are deleted)" .. (" "):rep(vim.o.columns), "ConflictRemoved" } } },
        virt_lines_above = from <= last,
      })
    else
      for row = from, to - 1 do
        highlight(buf, row, "ConflictKept")
      end
    end
  end
  if vim.api.nvim_win_is_valid(state.win) then
    local status = left > 0 and left .. " left to decide" or "all decided, :wqa saves"
    if #state.conflicts == 1 and vim.deep_equal(get(buf, 0, -1), { "" }) then
      -- jj refuses an empty result, and only takes a deletion this way
      local side = #state.conflicts[1].versions[1].lines == 0 and ":ours" or ":theirs"
      status = "this deletes the file: quit with :cqa, then `jj resolve -r <commit> --tool " .. side .. " <file>`"
    end
    vim.wo[state.win].winbar = "%#Title# RESULT: what gets saved, you can edit it %*  " .. status
  end

  -- the versions, their lines level with each other
  local text, groups = {}, {}
  for side in ipairs(state.panes) do
    text[side], groups[side] = {}, {}
  end
  local function push(side, line, group)
    table.insert(text[side], line)
    local row = #text[side]
    groups[side][row] = group
  end
  for i, c in ipairs(state.conflicts) do
    c.pane_row = #text[1] + 1
    local diffs = {}
    for side in ipairs(state.panes) do
      local version = c.versions[side]
      diffs[side] = changes(c.base, version and version.lines or c.base, c.many and #c.versions)
      local function button(choice, label, does, key)
        local mark = choices[i] == choice and "✓" or ""
        return ("[%s Keep %s ]%s (space gc%s)  "):format(mark, label, does, key)
      end
      if version then
        local does = diffs[side].summary ~= "" and " " .. diffs[side].summary or " changes nothing"
        local count = #state.conflicts > 1 and (" (conflict %d of %d)"):format(i, #state.conflicts) or ""
        -- keeping all of them only means something when each has lines
        local all = side == #c.versions
          and side > 1
          and not vim.iter(c.versions):any(function(v)
            return #v.lines == 0
          end)
        push(side, letter(side) .. count .. ": " .. version.name, "Title")
        push(
          side,
          button(side, letter(side), does, letter(side):lower())
            .. (all and button("all", side == 2 and "both" or "all", "", "+") or ""),
          "PmenuSel"
        )
      else
        push(side, "")
        push(side, "")
      end
    end
    for at = 0, #c.base do
      local rows = 0
      for side, diff in ipairs(diffs) do
        if at > 0 then
          local removed = diff.removed[at]
          push(side, c.versions[side] and (removed and "- " or "  ") .. c.base[at] or "", removed and "ConflictRemoved")
        end
        rows = math.max(rows, #(diff.added[at] or {}))
      end
      for n = 1, rows do
        for side, diff in ipairs(diffs) do
          local line = (diff.added[at] or {})[n]
          push(
            side,
            line and (c.many and "* " or "+ ") .. line or "",
            line and (c.many and "ConflictDiffers" or "ConflictAdded")
          )
        end
      end
    end
    for side in ipairs(state.panes) do
      push(side, "")
    end
  end
  for side, pane in ipairs(state.panes) do
    vim.bo[pane.buf].modifiable = true
    vim.api.nvim_buf_set_lines(pane.buf, 0, -1, false, text[side])
    vim.bo[pane.buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(pane.buf, deco, 0, -1)
    for row, group in pairs(groups[side]) do
      highlight(pane.buf, row - 1, group)
    end
  end
end

-- the conflict the cursor is on, in any of the three windows, else the next undecided one, else the first undecided
local function current(buf)
  local state = states[buf]
  local row = vim.api.nvim_win_get_cursor(0)[1]
  if vim.api.nvim_get_current_buf() ~= buf then
    for i = #state.conflicts, 1, -1 do
      if row >= state.conflicts[i].pane_row then
        return state.conflicts[i]
      end
    end
  end
  local next_one, first
  for _, c in ipairs(state.conflicts) do
    local from, to, choice = region(buf, c)
    if row > from and row <= math.max(to, from + 1) then
      return c
    end
    first = first or (not choice and c)
    next_one = next_one or (not choice and from >= row and c)
  end
  return next_one or first
end

-- put the cursor on `c` in the result, and its versions in view
local function go_to(buf, c)
  local state = states[buf]
  local from = region(buf, c)
  vim.api.nvim_set_current_win(state.win)
  vim.api.nvim_win_set_cursor(state.win, { math.min(from + 1, vim.api.nvim_buf_line_count(buf)), 0 })
  for _, pane in ipairs(state.panes) do
    if vim.api.nvim_win_is_valid(pane.win) then
      vim.api.nvim_win_call(pane.win, function()
        vim.fn.winrestview({ topline = c.pane_row, lnum = c.pane_row, col = 0 })
      end)
    end
  end
end

local function keep(buf, choice)
  local c = current(buf)
  if not c then
    return vim.notify("Every conflict is decided: put the cursor on one to change it")
  end
  local lines = choice == "all" and c.all or (c.versions[choice] or {}).lines
  if not lines then
    return
  end
  local from, to = region(buf, c)
  local whole_file = from == 0 and to == vim.api.nvim_buf_line_count(buf)
  vim.api.nvim_buf_set_lines(buf, from, to, false, lines)
  -- an emptied buffer keeps one blank line, which the next pick has to replace
  set_mark(buf, c, from, from + ((whole_file and #lines == 0) and 1 or #lines))
  draw(buf)
  go_to(buf, c)
end

local function jump(buf, step)
  local state = states[buf]
  local row = vim.api.nvim_win_get_cursor(state.win)[1]
  local first, last = step > 0 and 1 or #state.conflicts, step > 0 and #state.conflicts or 1
  for i = first, last, step do
    local from = region(buf, state.conflicts[i])
    if (from + 1 - row) * step > 0 then
      return go_to(buf, state.conflicts[i])
    end
  end
end

local function click(buf)
  local mouse = vim.fn.getmousepos()
  for _, pane in ipairs(states[buf].panes) do
    if pane.win == mouse.winid then
      local line = get(pane.buf, mouse.line - 1, mouse.line)[1] or ""
      for from, label, to in line:gmatch("()%[[^%[]- Keep (%w+) %]()") do
        if vim.startswith(line, "[") and mouse.column >= from and mouse.column < to then
          vim.api.nvim_win_set_cursor(pane.win, { mouse.line, 0 })
          return keep(buf, #label == 1 and label:byte() - 64 or "all")
        end
      end
    end
  end
end

local function set_keys(buf, on)
  local function map(key, desc, fn)
    vim.keymap.set("n", key, fn, { buffer = on, desc = desc })
  end
  for i in ipairs(states[buf].panes) do
    map("<leader>gc" .. letter(i):lower(), "Conflict: keep " .. letter(i), function()
      keep(buf, i)
    end)
  end
  map("<leader>gc+", "Conflict: keep them all", function()
    keep(buf, "all")
  end)
  map("]x", "Next conflict", function()
    jump(buf, 1)
  end)
  map("[x", "Previous conflict", function()
    jump(buf, -1)
  end)
end

local function close_panes(state)
  for _, pane in ipairs(state.panes) do
    if vim.api.nvim_buf_is_valid(pane.buf) then
      vim.api.nvim_buf_delete(pane.buf, { force = true })
    end
  end
  state.panes = {}
end

local function open_panes(buf)
  local state = states[buf]
  local count = vim.iter(state.conflicts):fold(1, function(most, c)
    return math.max(most, #c.versions)
  end)
  for side = 1, count do
    local pane = vim.api.nvim_create_buf(false, true)
    vim.bo[pane].bufhidden = "wipe"
    local win = vim.api.nvim_open_win(pane, false, {
      split = side == 1 and "above" or "right",
      win = side == 1 and state.win or state.panes[side - 1].win,
    })
    for option, value in pairs({
      number = false,
      relativenumber = false,
      signcolumn = "no",
      foldcolumn = "0",
      statuscolumn = "",
      wrap = false,
      list = false,
      spell = false,
      cursorline = false,
      scrollbind = true,
      winfixbuf = true,
    }) do
      vim.api.nvim_set_option_value(option, value, { win = win, scope = "local" })
    end
    state.panes[side] = { buf = pane, win = win }
    vim.keymap.set("n", "<LeftRelease>", function()
      click(buf)
    end, { buffer = pane })
    vim.keymap.set("n", "<CR>", function()
      keep(buf, side)
    end, { buffer = pane, desc = "Conflict: keep this version" })
  end
  for _, pane in ipairs(state.panes) do
    set_keys(buf, pane.buf)
    vim.api.nvim_win_set_width(pane.win, math.floor(vim.o.columns / count))
  end
  set_keys(buf, buf)
  draw(buf)
  local rows = vim.api.nvim_buf_line_count(state.panes[1].buf)
  vim.api.nvim_win_set_height(state.panes[1].win, math.min(rows, math.floor(vim.o.lines / 2)))
end

-- after an undo the markers can be back: find the conflicts that are undecided again
local function sync(buf)
  local state = states[buf]
  local i = 1
  for _, found in ipairs(parse(get(buf, 0, -1))) do
    for k = i, #state.conflicts do
      if state.conflicts[k].text == found.text then
        set_mark(buf, state.conflicts[k], found.from, found.to)
        i = k + 1
        break
      end
    end
  end
  draw(buf)
end

-- step over an undecided conflict's hidden markers, which nvim would otherwise reveal line by line
local function skip_hidden(buf)
  local state = states[buf]
  local row = vim.api.nvim_win_get_cursor(0)[1]
  for _, c in ipairs(state.conflicts) do
    local from, to, choice = region(buf, c)
    if not choice and row > from + 1 and row <= to then
      local down = (state.row or 1) <= row and to < vim.api.nvim_buf_line_count(buf)
      row = down and to + 1 or from + 1
      vim.api.nvim_win_set_cursor(0, { row, 0 })
      break
    end
  end
  state.row = row
end

function M.open(buf)
  local conflicts = parse(get(buf, 0, -1))
  if states[buf] then
    close_panes(states[buf])
    states[buf] = nil
  end
  if #conflicts == 0 or vim.bo[buf].buftype ~= "" or vim.wo.diff or vim.api.nvim_get_current_buf() ~= buf then
    return
  end
  local state = { conflicts = conflicts, panes = {}, win = vim.api.nvim_get_current_win() }
  states[buf] = state
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, c in ipairs(conflicts) do
    set_mark(buf, c, c.from, c.to)
  end
  vim.wo[state.win].conceallevel = math.max(vim.wo[state.win].conceallevel, 1) -- 0 would show the markers
  open_panes(buf)
  go_to(buf, conflicts[1])

  local group = vim.api.nvim_create_augroup("conflicts_" .. buf, { clear = true })
  local function on(events, fn)
    vim.api.nvim_create_autocmd(events, {
      group = group,
      buffer = buf,
      callback = function()
        if states[buf] == state then
          fn()
        end
      end,
    })
  end
  on({ "TextChanged", "InsertLeave" }, function()
    sync(buf)
  end)
  on("CursorMoved", function()
    if vim.api.nvim_get_current_win() == state.win then
      skip_hidden(buf)
    end
  end)
  -- :q in the result quits, not leaving the versions open; they come back if it's refused (unsaved changes)
  on("QuitPre", function()
    if vim.api.nvim_get_current_win() ~= state.win then
      return
    end
    close_panes(state)
    vim.schedule(function()
      if vim.api.nvim_win_is_valid(state.win) and vim.api.nvim_win_get_buf(state.win) == buf then
        open_panes(buf)
        vim.api.nvim_set_current_win(state.win)
      end
    end)
  end)
  on("BufWinLeave", function()
    vim.schedule(function()
      if states[buf] == state and #vim.fn.win_findbuf(buf) == 0 then
        close_panes(state)
        states[buf] = nil
        if vim.api.nvim_win_is_valid(state.win) then
          vim.wo[state.win].winbar = ""
        end
      end
    end)
  end)
end

function M.setup()
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWinEnter" }, {
    group = vim.api.nvim_create_augroup("conflicts", { clear = true }),
    callback = function(event)
      if event.event == "BufWinEnter" and states[event.buf] then
        return
      end
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(event.buf) and (event.event == "BufReadPost" or not states[event.buf]) then
          M.open(event.buf)
        end
      end)
    end,
  })
end

return M
