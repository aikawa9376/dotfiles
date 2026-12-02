local M = {}

-- Pane headers keep a separator tail; a long model title must be ellipsized
-- instead of pushing the tail past the window edge where it would wrap.
function M.run()
  local sections = require("lazyagent.acp.view_buffer.sections")
  local source_win = vim.api.nvim_get_current_win()
  vim.cmd("vsplit")
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(win, buf)
  vim.api.nvim_win_set_width(win, 40)
  local renderer = require("lazyagent.acp.view_buffer.render").new({
    section_heading_for_line = sections.section_heading_for_line,
    replace_heading_token = sections.replace_heading_token,
    section_style_for_line = sections.section_style_for_line,
    line_has_tail = sections.line_has_tail,
    first_visible_window = function() return vim.fn.win_findbuf(buf)[1] end,
    fancy_mode_enabled = function() return false end,
    provider_for_bufnr = function() return "Codex" end,
    strdisplaywidth = vim.fn.strdisplaywidth,
    layout_entry = function() return {} end,
    transcript_line_count = function() return vim.api.nvim_buf_line_count(buf) end,
    replace_buffer_lines = function() end,
    transcript_ns = vim.api.nvim_create_namespace("lazyagent_header_tail_spec"),
    ensure_highlights = function() end,
    preserve_assistant_icon = true,
  })
  local long = "─ 󰭹 Codex 6.1 Sol Extra High Reasoning Preview · 2026-10-24 08:14 " .. string.rep("─", 8)
  local short = "─ 󰍩 User · 2026-10-24 08:13 " .. string.rep("─", 8)
  local out = renderer.normalize_header_lines(buf, { long, short })
  assert(vim.fn.strdisplaywidth(out[1]) <= 40, "long header fits the pane width")
  assert(out[1]:find("…", 1, true), "long header title is ellipsized")
  assert(out[1]:find("Codex 6.1", 1, true), "model name start is preserved")
  assert(out[1]:match("─+$"), "long header keeps a separator tail")
  assert(sections.section_heading_for_line(out[1]), "truncated header is still recognized")
  assert(vim.fn.strdisplaywidth(out[2]) == 40, "short header tail fills the width")
  assert(not out[2]:find("…", 1, true), "short header is untouched")
  vim.api.nvim_win_close(win, true)
  vim.api.nvim_buf_delete(buf, { force = true })
  vim.api.nvim_set_current_win(source_win)
end

return M
