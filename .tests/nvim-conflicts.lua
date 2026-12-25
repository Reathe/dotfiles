-- nvim's merge conflict view: picking a version writes it into the file, picking again replaces it, undo brings the
-- conflict back, and leaving the file closes the panes. Run: nvim --clean --headless -l .tests/nvim-conflicts.lua
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(debug.getinfo(1, "S").source:sub(2))))
vim.g.mapleader = " "
dofile(root .. "/dot_config/.nvim/lua/config/conflicts.lua").setup()

local function settle()
	vim.wait(50, function()
		return false
	end)
end
local function keys(input)
	vim.o.undolevels = vim.o.undolevels -- each call is its own undo step, as when typed
	vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(input, true, false, true), "mx", false)
	vim.api.nvim_exec_autocmds("TextChanged", { buffer = 0 }) -- not fired without a screen
	settle()
end
local function expect(what, want)
	local got = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|")
	assert(got == want, ("%s:\n  want %s\n  got  %s"):format(what, want, got))
end

local file = vim.fn.tempname()
local text = 'top\n<<<<<<< x "one"\n||||||| b\nold\n=======\nold\nnew\n>>>>>>> y "two"\nmid\n'
	.. '<<<<<<< x "one"\n1\n||||||| b\n0\n=======\n2\n>>>>>>> y "two"\nend'
vim.fn.writefile(vim.split(text, "\n"), file)
vim.cmd.edit(file)
settle()
assert(#vim.api.nvim_list_wins() == 3, "two versions and the result")
local original = text:gsub("\n", "|")
expect("nothing picked", original)

keys("gg gcb")
local second = original:match("mid|.*")
expect("keep B", "top|old|new|" .. second)
keys(" gca")
expect("change to A, which deletes the lines", "top|" .. second)
keys("u")
expect("undo A", "top|old|new|" .. second)
keys("u")
expect("undo B", original)
keys(" gca")
keys("]x gc+")
expect("A, then both on the next conflict", "top|mid|1|2|end")
keys("[x gcb")
expect("back to the first", "top|old|new|mid|1|2|end")

-- 3 versions, in the markers jj uses for them; the first and last are the same, so two are shown
vim.cmd("silent write")
local three = 'top\n<<<<<<< conflict 1 of 1\n+++++++ x 1 "one"\nend\n------- b 1 "base"\n+++++++ y 2 "two"\nmore\nend\n'
	.. '------- b 2 "base"\nold\n+++++++ z 3 "three"\nend\n>>>>>>> conflict 1 of 1 ends\nlast'
vim.fn.writefile(vim.split(three, "\n"), file)
vim.cmd.edit({ file, bang = true })
settle()
assert(#vim.api.nvim_list_wins() == 3, "the same version twice is shown once")
keys("gg gcb")
expect("keep the second of 3", "top|more|end|last")
keys(" gca")
expect("change to the first", "top|end|last")
vim.fn.writefile(vim.split(three:gsub('"three"\nend', '"three"\nother'), "\n"), file)
vim.cmd.edit({ file, bang = true })
settle()
assert(#vim.api.nvim_list_wins() == 4, "three versions and the result")
keys("gg gcc")
expect("keep the third", "top|other|last")

vim.cmd("silent write")
vim.cmd.edit(vim.fn.tempname())
settle()
assert(#vim.api.nvim_list_wins() == 1, "the versions close with the file")
assert(vim.wo.winbar == "", "and the result's title goes")
print("ok\n")
