-- Regression tests for Neovim's native scrollbind in CodeDiff-shaped panes.

local function make_window(lines, filler_count, filler_row, filler_above)
  vim.cmd("enew")
  local bufnr = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.wo.wrap = false

  if filler_count and filler_count > 0 then
    local namespace = vim.api.nvim_create_namespace("scrollbind_test")
    local virt_lines = {}
    for i = 1, filler_count do
      virt_lines[i] = { { string.format("filler %02d", i), "Comment" } }
    end
    vim.api.nvim_buf_set_extmark(bufnr, namespace, filler_row, 0, { virt_lines = virt_lines, virt_lines_above = filler_above })
  end

  return vim.api.nvim_get_current_win()
end

local function make_content(prefix, count)
  local lines = {}
  for i = 1, count do
    lines[i] = string.format("%s%03d", prefix, i)
  end
  return lines
end

local function topline(win)
  return vim.api.nvim_win_call(win, function()
    return vim.fn.line("w0")
  end)
end

describe("native scrollbind", function()
  local original_lines

  before_each(function()
    original_lines = vim.o.lines
    vim.o.lines = 16
    vim.cmd("tabnew")
  end)

  after_each(function()
    vim.o.lines = original_lines
    pcall(vim.cmd, "tabclose!")
  end)

  it("enables native scrollbind on both side-by-side panes", function()
    local left = make_window({ "left" })
    vim.cmd("rightbelow vsplit")
    local right = make_window({ "right" })

    require("codediff.ui.view.render").establish_scrollbind(left, right, vim.api.nvim_win_get_buf(left), vim.api.nvim_win_get_buf(right), { changes = {} }, { 1, 0 }, { 1, 0 })

    assert.is_true(vim.wo[left].scrollbind)
    assert.is_true(vim.wo[right].scrollbind)
  end)

  it("keeps filler above line 1 aligned for a top insertion and a top modification", function()
    local left = make_window(make_content("C", 60), 8, 0, true)
    vim.cmd("rightbelow vsplit")
    local right = make_window(vim.list_extend(make_content("I", 8), make_content("C", 60)))
    local establish, left_buf, right_buf = require("codediff.ui.view.render").establish_scrollbind, vim.api.nvim_win_get_buf(left), vim.api.nvim_win_get_buf(right)

    vim.api.nvim_set_current_win(left)
    establish(left, right, left_buf, right_buf, { changes = { { original = { start_line = 1, end_line = 1 }, modified = { start_line = 1, end_line = 9 } } } }, { 1, 0 }, { 1, 0 })
    assert.equals(8, vim.api.nvim_win_call(left, vim.fn.winsaveview).topfill)
    vim.api.nvim_set_current_win(right)
    vim.api.nvim_feedkeys("5\5", "nx", false)
    assert.equals(3, vim.api.nvim_win_call(left, vim.fn.winsaveview).topfill)
  end)

  it("keeps scrolling monotonic through a full-screen filler block", function()
    -- Neovim reverted #41519 in 0c9012f; version 0.13 alone no longer
    -- guarantees this upstream behavior. Keep the strict repro opt-in for
    -- builds carrying its replacement, rather than hiding oscillation here.
    if vim.env.CODEDIFF_TEST_UPSTREAM_SCROLLBIND ~= "1" then
      pending("Neovim #41519 was reverted; opt in with CODEDIFF_TEST_UPSTREAM_SCROLLBIND=1 on a fixed build")
    end

    local left = make_window(make_content("C", 60), 30, 19)
    vim.cmd("rightbelow vsplit")
    local right_lines = make_content("C", 20)
    for i = 1, 30 do
      right_lines[#right_lines + 1] = string.format("I%03d", i)
    end
    for i = 21, 60 do
      right_lines[#right_lines + 1] = string.format("C%03d", i)
    end
    local right = make_window(right_lines)

    vim.wo[left].scrollbind = true
    vim.wo[right].scrollbind = true
    vim.api.nvim_set_current_win(right)
    vim.cmd("syncbind")

    local previous = 0
    local max_backjump = 0
    for _ = 1, 40 do
      vim.cmd("normal! \5")
      local current = topline(left)
      if current < previous then
        max_backjump = math.max(max_backjump, previous - current)
      end
      previous = current
    end

    assert.is_true(max_backjump <= 1, "native scrollbind must not oscillate; max backward jump was " .. max_backjump)
  end)
end)
