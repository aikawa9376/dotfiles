local M = {}
local viewport = require("lazyagent.acp.view_buffer.viewport")

function M.new(ctx)
  local section_heading_for_line = ctx.section_heading_for_line
  local replace_heading_token = ctx.replace_heading_token
  local FANCY_SECTION_LABELS = ctx.fancy_section_labels
  local first_visible_window = ctx.first_visible_window
  local fancy_mode_enabled = ctx.fancy_mode_enabled
  local strdisplaywidth = ctx.strdisplaywidth
  local layout_entry = ctx.layout_entry
  local transcript_line_count = ctx.transcript_line_count
  local replace_buffer_lines = ctx.replace_buffer_lines
  local buffer_is_visible = ctx.buffer_is_visible
  local pinned_section_rows = ctx.pinned_section_rows
  local pinned_rows_for_buffer = ctx.pinned_rows_for_buffer
  local line_has_tail = ctx.line_has_tail
  local section_style_for_line = ctx.section_style_for_line
  local provider_for_bufnr = ctx.provider_for_bufnr or function(_) return nil end
  local resolve_assistant_icon = require("lazyagent.acp.view_buffer.sections").resolve_assistant_icon
  local diff_view = setmetatable({}, {
    __index = function(_, key)
      local view = ctx.diff_view and ctx.diff_view() or nil
      return view and view[key] or nil
    end,
  })
  local transcript_ns = ctx.transcript_ns
  local ACP_PIN_ICON = ctx.acp_pin_icon
  local DECORATE_PREFETCH_MARGIN = ctx.decorate_prefetch_margin
  local ensure_highlights = ctx.ensure_highlights
  local INCREMENTAL_NORMALIZE_LOOKBACK = 256

  local transcript_source_lines
  local normalize_header_lines

  local function shallow_list_copy(list)
    local out = {}
    for idx = 1, #list do
      out[idx] = list[idx]
    end
    return out
  end

  local function tail_prefix(line)
    return (line:gsub("[%s─]+$", ""))
  end

  local function truncate_header(line, width)
    if strdisplaywidth(line) <= width then return line end
    local text = ""
    for index = 0, vim.fn.strchars(line) - 1 do
      local char = vim.fn.strcharpart(line, index, 1)
      if strdisplaywidth(text .. char .. "…") > width then break end
      text = text .. char
    end
    return text .. "…"
  end

  local function fancy_header_line(line)
    local heading = section_heading_for_line(line)
    local replacement = heading and FANCY_SECTION_LABELS[heading] or nil
    if not replacement or line:find(replacement, 1, true) then
      return line
    end
    return replace_heading_token(line, heading, replacement)
  end

  local function header_target_width(bufnr)
    local win = first_visible_window(bufnr)
    if not win or not vim.api.nvim_win_is_valid(win) then
      return nil
    end
    return math.max(0, vim.api.nvim_win_get_width(win))
  end

  local function overlay_target_width(bufnr)
    local win = first_visible_window(bufnr)
    if not win or not vim.api.nvim_win_is_valid(win) then
      return 80
    end
    return math.max(12, vim.api.nvim_win_get_width(win) - 2)
  end

  local function line_diff_range(left, right)
    left = type(left) == "table" and left or {}
    right = type(right) == "table" and right or {}

    local max_len = math.max(#left, #right)
    local first_diff = nil
    for idx = 1, max_len do
      if left[idx] ~= right[idx] then
        first_diff = idx
        break
      end
    end
    if not first_diff then
      return nil, nil, nil
    end

    local left_tail = #left
    local right_tail = #right
    while left_tail >= first_diff and right_tail >= first_diff and left[left_tail] == right[right_tail] do
      left_tail = left_tail - 1
      right_tail = right_tail - 1
    end

    return first_diff, left_tail, right_tail
  end

  transcript_source_lines = function(bufnr, start_idx, end_idx)
    local raw = layout_entry(bufnr).transcript_source_lines
    if type(raw) ~= "table" then
      return vim.api.nvim_buf_get_lines(bufnr, start_idx, end_idx, false)
    end

    local start_row = math.max(0, tonumber(start_idx) or 0)
    local stop_row = end_idx == -1 and #raw or math.max(start_row, tonumber(end_idx) or #raw)
    stop_row = math.min(#raw, stop_row)

    local lines = {}
    for idx = start_row + 1, stop_row do
      lines[#lines + 1] = raw[idx]
    end
    return lines
  end

  local function incremental_normalize_start(bufnr, start_idx)
    start_idx = math.max(0, tonumber(start_idx) or 0)
    if start_idx <= 0 then
      return 0
    end

    local transcript_stop = transcript_line_count(bufnr)
    local stop_row = math.min(transcript_stop, start_idx + 1)
    local lines = transcript_source_lines(bufnr, 0, stop_row)
    local boundary_row = nil
    local boundary_kind = nil

    for row = #lines, 1, -1 do
      local line = lines[row] or ""
      if line:match("^%s*```") then
        boundary_row = row
        boundary_kind = "fence"
        break
      elseif section_heading_for_line(line) then
        boundary_row = row
        boundary_kind = "heading"
        break
      end
    end

    if not boundary_row then
      return math.max(0, start_idx - INCREMENTAL_NORMALIZE_LOOKBACK)
    end
    if boundary_kind == "heading" then
      return math.max(0, boundary_row - 1)
    end

    local section_row = 1
    for row = boundary_row - 1, 1, -1 do
      if section_heading_for_line(lines[row] or "") then
        section_row = row
        break
      end
    end

    local fence_count = 0
    local previous_fence_row = nil
    for row = section_row, boundary_row do
      if (lines[row] or ""):match("^%s*```") then
        if row < boundary_row then
          previous_fence_row = row
        end
        fence_count = fence_count + 1
      end
    end

    if fence_count % 2 == 1 then
      return math.max(0, boundary_row - 1)
    end
    if boundary_row == start_idx + 1 and previous_fence_row then
      return math.max(0, previous_fence_row - 1)
    end
    return math.min(transcript_stop, boundary_row)
  end

  local function normalize_transcript_display(bufnr, start_idx, ranges)
    if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
      return nil
    end

    local transcript_stop = transcript_line_count(bufnr)
    if transcript_stop <= 0 then
      return nil
    end

    local normalize_start = start_idx == nil and 0 or math.min(transcript_stop, math.max(0, math.floor(start_idx)))
    if normalize_start > 0 then
      normalize_start = incremental_normalize_start(bufnr, normalize_start)
    end

    local entry = layout_entry(bufnr)
    if not entry.transcript_source_lines then
      entry.transcript_source_lines = shallow_list_copy(entry.metadata_source_lines
        or vim.api.nvim_buf_get_lines(bufnr, 0, transcript_stop, false))
    end
    local source = transcript_source_lines(bufnr, normalize_start, transcript_stop)
    local normalized = source
    if not ranges then
      normalized = select(1, normalize_header_lines(bufnr, normalized))
    else
      normalized = shallow_list_copy(source)
      for _, range in ipairs(ranges) do
        local headers = normalize_header_lines(bufnr, vim.list_slice(source, range[1] + 1, range[2]))
        for idx, line in ipairs(headers) do normalized[range[1] + idx] = line end
      end
    end
    if diff_view and type(diff_view.normalize_diff_display_lines) == "function" then
      normalized = select(1, diff_view.normalize_diff_display_lines(
        bufnr,
        normalized,
        header_target_width(bufnr),
        normalize_start,
        ranges
      ))
    end

    if ranges then
      local changed_start
      -- Repair wrapper fences outside the viewport too: their delimiter length
      -- controls Markdown injection boundaries throughout the buffer.
      for idx, line in ipairs(normalized) do
        if line ~= source[idx] and line:match("^%s*```") then
          local row = idx - 1
          local current = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
          if current ~= line then
            replace_buffer_lines(bufnr, row, row + 1, { line })
            changed_start = changed_start and math.min(changed_start, row) or row
          end
        end
      end
      for _, range in ipairs(ranges) do
        local current = vim.api.nvim_buf_get_lines(bufnr, range[1], range[2], false)
        local target = vim.list_slice(normalized, range[1] + 1, range[2])
        local first, last, target_last = line_diff_range(current, target)
        if first then
          local row = range[1] + first - 1
          replace_buffer_lines(bufnr, row, range[1] + last, vim.list_slice(target, first, target_last))
          changed_start = changed_start and math.min(changed_start, row) or row
        end
      end
      return changed_start
    end

    local current = vim.api.nvim_buf_get_lines(bufnr, normalize_start, transcript_stop, false)
    local first_diff, current_last, normalized_last = line_diff_range(current, normalized)
    if not first_diff then
      return nil
    end

    replace_buffer_lines(
      bufnr,
      normalize_start + first_diff - 1,
      normalize_start + current_last,
      vim.list_slice(normalized, first_diff, normalized_last)
    )
    return normalize_start + first_diff - 1
  end

  local function visible_transcript_ranges(bufnr, margin)
    return viewport.ranges(bufnr, margin, transcript_line_count(bufnr))
  end

  normalize_header_lines = function(bufnr, lines)
    local width = header_target_width(bufnr)
    local fancy = fancy_mode_enabled(bufnr)
    local provider = provider_for_bufnr(bufnr)
    local assistant_icon_mode = ctx.assistant_icon_mode_for_bufnr and ctx.assistant_icon_mode_for_bufnr(bufnr) or "bubble"
    local changed = false
    local normalized = nil
    for idx, line in ipairs(lines) do
      local rebuilt = ctx.preserve_assistant_icon and line or resolve_assistant_icon(line, provider, assistant_icon_mode)
      if fancy and (rebuilt:match("^─ ") or rebuilt:match("^╭─ ")) then
        rebuilt = fancy_header_line(rebuilt)
      end
      if width and width > 0 and rebuilt:match("^─ ") and line_has_tail(rebuilt) then
        local prefix = tail_prefix(rebuilt)
        local min_tail = ctx.truncate_headers and 0 or 4
        -- Long titles (model names, timestamps) must not push the rule past the
        -- window edge and wrap; ellipsize the title so a short rule still fits.
        local max_prefix = width - 1 - min_tail
        if min_tail > 0 and max_prefix > 4 and strdisplaywidth(prefix) > max_prefix then
          prefix = truncate_header(prefix, max_prefix)
        end
        local prefix_width = strdisplaywidth(prefix)
        local tail_len = math.max(min_tail, width - prefix_width - 1)
        rebuilt = tail_len > 0 and (prefix .. " " .. string.rep("─", tail_len)) or prefix
      end
      if ctx.truncate_headers and width and width > 0 and section_heading_for_line(rebuilt) then
        rebuilt = truncate_header(rebuilt, width)
      end
      if rebuilt ~= line then
        normalized = normalized or shallow_list_copy(lines)
        normalized[idx] = rebuilt
        changed = true
      end
    end

    return normalized or lines, changed
  end

  local function decorate_transcript_range(bufnr, start_idx, end_idx)
    if not vim.api.nvim_buf_is_valid(bufnr) then
      return
    end

    ensure_highlights()
    local transcript_stop = transcript_line_count(bufnr)
    local range_start = math.max(0, tonumber(start_idx) or 0)
    local range_stop = math.max(range_start, math.min(transcript_stop, tonumber(end_idx) or transcript_stop))
    if range_start >= range_stop then
      return
    end

    local lines = vim.api.nvim_buf_get_lines(bufnr, range_start, range_stop, false)
    local normalized, changed = normalize_header_lines(bufnr, lines)
    if changed then
      replace_buffer_lines(bufnr, range_start, range_stop, normalized)
      lines = normalized
    end

    vim.api.nvim_buf_clear_namespace(bufnr, transcript_ns, range_start, range_stop)
    local entry = layout_entry(bufnr)
    local display_meta = entry.transcript_display_meta or {}
    local heading_rows = type(display_meta.heading_rows) == "table" and display_meta.heading_rows or {}
    local pinned_rows = type(display_meta.pinned_rows) == "table" and display_meta.pinned_rows or nil
    if type(pinned_rows) ~= "table" then
      pinned_rows = type(pinned_rows_for_buffer) == "function"
          and pinned_rows_for_buffer(bufnr)
        or pinned_section_rows(bufnr, vim.api.nvim_buf_get_lines(bufnr, 0, transcript_stop, false))
      display_meta.pinned_rows = pinned_rows
      entry.transcript_display_meta = display_meta
    end
    for idx, line in ipairs(lines) do
      local row = range_start + idx - 1
      local header_hl = nil
      if line:match("^─ ") or line:match("^╭─ ") then
        header_hl = section_style_for_line(line)
      else
        local card_heading = heading_rows[row + 1]
        if card_heading == "title" then
          header_hl = "LazyAgentACPCardTitle"
        elseif card_heading == "field" then
          header_hl = "LazyAgentACPCardField"
        end
      end
      if header_hl then
        -- Prefer using vim.highlight.range for a full-line highlight region. Fall back to
        -- extmark or nvim_buf_add_highlight if not available.
        local ok = pcall(function()
          local start_pos = { row, 0 }
          local end_pos = { row, #line }
          vim.highlight.range(bufnr, transcript_ns, header_hl, start_pos, end_pos)
        end)
        if not ok then
          pcall(function()
            vim.api.nvim_buf_set_extmark(bufnr, transcript_ns, row, 0, { hl_group = header_hl, hl_eol = true })
          end)
        end
      end
      if pinned_rows[row + 1] then
        pcall(vim.api.nvim_buf_set_extmark, bufnr, transcript_ns, row, 0, {
          virt_text = { { " " .. ACP_PIN_ICON, "LazyAgentACPPinIcon" } },
          virt_text_pos = "right_align",
          priority = 250,
        })
      end
    end
  end

  local function refresh_viewport(bufnr, force, changed_start)
    if not vim.api.nvim_buf_is_valid(bufnr) or not buffer_is_visible(bufnr) then return false end
    local entry = layout_entry(bufnr)
    local tick = vim.api.nvim_buf_get_changedtick(bufnr)
    local width = header_target_width(bufnr)
    local stop = transcript_line_count(bufnr)
    local painted_ranges = entry.viewport_ranges or {}
    if type(changed_start) == "number" and entry.viewport_count and stop >= entry.viewport_count
      and stop - entry.viewport_count <= DECORATE_PREFETCH_MARGIN then
      painted_ranges = vim.deepcopy(painted_ranges)
      local next_ranges = visible_transcript_ranges(bufnr, DECORATE_PREFETCH_MARGIN)
      for _, range in ipairs(painted_ranges) do
        if range[2] == entry.viewport_count then
          for _, next_range in ipairs(next_ranges) do
            if next_range[1] < range[2] and next_range[2] > range[1] then
              range[1] = math.max(range[1], next_range[1])
              range[2] = next_range[2]
              break
            end
          end
        end
      end
    end
    local visible = visible_transcript_ranges(bufnr, 20)
    local covered = entry.viewport_width == width and viewport.contains(painted_ranges, visible)
    if not force and entry.viewport_tick == tick and covered then return false end
    local ranges = covered and painted_ranges or visible_transcript_ranges(bufnr, DECORATE_PREFETCH_MARGIN)
    local normalize_ranges = ranges
    if covered and type(changed_start) == "number" then
      local boundary = incremental_normalize_start(bufnr, changed_start)
      normalize_ranges = {}
      for _, range in ipairs(ranges) do
        if range[2] > boundary then
          normalize_ranges[#normalize_ranges + 1] = { math.max(range[1], boundary), range[2] }
        end
      end
    end
    normalize_transcript_display(bufnr, nil, normalize_ranges)
    vim.api.nvim_buf_clear_namespace(bufnr, transcript_ns, 0, -1)
    for _, range in ipairs(ranges) do
      decorate_transcript_range(bufnr, range[1], range[2])
    end
    diff_view.decorate_diff_blocks(bufnr)
    entry.viewport_ranges = ranges
    entry.viewport_width = width
    entry.viewport_tick = vim.api.nvim_buf_get_changedtick(bufnr)
    entry.viewport_count = stop
    return true
  end

  local function decorate_buffer(bufnr)
    if not vim.api.nvim_buf_is_valid(bufnr) then return end
    if buffer_is_visible(bufnr) then
      refresh_viewport(bufnr, true)
    end
  end

  return {
    header_target_width = header_target_width,
    overlay_target_width = overlay_target_width,
    transcript_source_lines = transcript_source_lines,
    normalize_transcript_display = normalize_transcript_display,
    normalize_header_lines = normalize_header_lines,
    decorate_transcript_range = decorate_transcript_range,
    decorate_buffer = decorate_buffer,
    refresh_viewport = refresh_viewport,
  }
end

return M
