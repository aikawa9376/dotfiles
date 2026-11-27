-- nvim --headless --clean -u NONE -l .config/nvim/tests/noice_acp_layout.lua
-- Uses an isolated attached UI and installed Inkstone/Noice/Nui/Markdown parsers.
local root = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')))
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '--clean', '-u', 'NONE', '-i', 'NONE', '-n' }, { rpc = true })
local function lua(code, ...) return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... }) end
vim.rpcrequest(child, 'nvim_ui_attach', 100, 35, { rgb = true })
local ok, result = xpcall(function()
  lua([=[
    local root = ...
    vim.opt.rtp:prepend(root)
    vim.opt.rtp:append(root .. '/lua/plugins/lazyagent')
    for _, name in ipairs({ 'inkstone.nvim', 'noice.nvim', 'nui.nvim' }) do
      vim.opt.rtp:append(vim.fn.stdpath('data') .. '/lazy/' .. name)
    end
    vim.opt.rtp:append(vim.fn.stdpath('data') .. '/site')
    vim.o.laststatus, vim.o.cmdheight, vim.o.winborder = 3, 0, 'single'
    local inkstone = dofile(root .. '/lua/plugins/inkstone.lua')
    inkstone.init()
    require('inkstone').setup(inkstone.opts)
    require('inkstone.core.manager').init()
    local noice = dofile(root .. '/lua/plugins/noice.lua')
    noice.config(nil, noice.opts)

    local client = { id = 8100, name = 'lua_ls' }
    local get_client = vim.lsp.get_client_by_id
    vim.lsp.get_client_by_id = function(id)
      return id == client.id and client or get_client(id)
    end
    local function progress(value)
      vim.api.nvim_exec_autocmds('LspProgress', { pattern = value.kind,
        data = { client_id = client.id, params = { token = 'acp-layout', value = value } } })
    end

    local path = vim.fn.tempname() .. '-noice-acp.log'
    vim.fn.writefile({ '─ Assistant ─', '', string.rep('日本語の整形された段落です。', 18), '',
      '| Name | Description |', '| --- | --- |', '| First | ' .. string.rep('テストです。', 15) .. ' |',
      '', '```lua', 'local result = 42', '```', '', 'End of response.' }, path)
    local state = require('lazyagent.logic.state')
    state.opts = { acp = { footer_animation = false } }
    local view = require('lazyagent.acp.view_buffer')
    local source = vim.api.nvim_get_current_win()
    local pane, info
    view.create_pane({ transcript_path = path, size = '60%', is_vertical = true,
      acp = { agent_name = 'noice-layout-test', source_winid = source },
    }, function(id, value) pane, info = id, value end)
    assert(vim.wait(3000, function() return info ~= nil end, 5), 'pane creation timed out')
    local session = { pane_id = pane, agent_name = 'noice-layout-test', backend = 'buffer_acp',
      acp_ready = true, transcript_path = path, view_state = {} }
    state.sessions[session.agent_name] = session
    view.on_session_created(session)
    view.resume_follow(pane)
    local buf, win = info.bufnr, info.winid
    local ui = require('inkstone.core.ui')
    local mini = require('noice.view').get_view('mini')
    local function popup_window()
      local popup = mini.view._nui
      if popup and popup.winid and vim.api.nvim_win_is_valid(popup.winid) then return popup.winid end
    end
    local popup_resizes = 0
    vim.api.nvim_create_autocmd('WinResized', {
      callback = function()
        if vim.tbl_contains(vim.v.event.windows, popup_window()) then popup_resizes = popup_resizes + 1 end
      end,
    })

    _G.acp_layout_test = {
      progress = progress,
      source = source,
      snapshot = function()
        return { renders = ui.cache[buf] and ui.cache[buf].n or 0, width = vim.api.nvim_win_get_width(win),
          marks = vim.api.nvim_buf_get_extmarks(buf, ui.ns, 0, -1, { details = true }),
          height = vim.api.nvim_win_text_height(win, {}).all, linebreak = vim.wo[win].linebreak,
          tick = vim.api.nvim_buf_get_changedtick(buf), cursor = vim.api.nvim_win_get_cursor(win),
          view = vim.api.nvim_win_call(win, vim.fn.winsaveview) }
      end,
      popup = function()
        local window = popup_window()
        return { win = window, resize_count = popup_resizes,
          width = window and vim.api.nvim_win_get_width(window),
          text = window and table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(window), 0, -1, false), '\n') }
      end,
      dismiss = function() mini:dismiss() end,
      resize_acp = function() vim.api.nvim_win_set_width(win, vim.api.nvim_win_get_width(win) - 8) end,
      cleanup = function()
        require('noice').disable()
        view.kill_pane(pane, session)
        state.sessions[session.agent_name] = nil
        vim.fn.delete(path)
      end,
    }
  ]=], root)

  -- Keep each step in its own RPC so the child can dispatch native WinResized
  -- between progress updates, as it does during real editing.
  local function wait_for(condition, message)
    assert(vim.wait(3000, condition, 10), message)
  end
  local function snapshot() return lua('return acp_layout_test.snapshot()') end
  local function popup() return lua('return acp_layout_test.popup()') end
  local function progress(value) lua('acp_layout_test.progress(...)', value) end
  local function settled()
    local before
    wait_for(function()
      local state = snapshot()
      if state.renders == 0 or #state.marks == 0 or state.linebreak then
        before = nil
        return false
      end
      local now = vim.uv.now()
      if not before or not vim.deep_equal(before.state, state) then
        before = { state = state, time = now }
      end
      return now - before.time >= 400
    end, 'ACP viewport did not settle')
    return before.state
  end

  local function check_progress(label)
    local before = settled()
    progress({ kind = 'begin', title = 'Loading workspace', percentage = 0 })
    wait_for(function() return popup().win ~= nil end, 'Noice LSP progress popup did not open')
    for index = 1, 6 do
      local previous = popup()
      local message = ('Pass %d: '):format(index) .. string.rep('workspace ', index % 2 == 0 and 1 or 3) .. 'indexing'
      progress({ kind = 'report', message = message, percentage = index * 10 })
      wait_for(function()
        local current = popup()
        return current.win == previous.win and current.width ~= previous.width
          and current.resize_count > previous.resize_count and current.text:find(message, 1, true)
      end, 'Noice LSP progress popup did not update and resize')
      assert(vim.deep_equal(snapshot(), before), label .. ': Noice progress changed the ACP layout at update ' .. index)
    end
    progress({ kind = 'end' })
    wait_for(function()
      local current = popup()
      return current.text and current.text:find('✔ Loading workspace', 1, true)
    end, 'Noice did not display the LSP completion message')
    lua('acp_layout_test.dismiss()')
    wait_for(function() return popup().win == nil end, 'Noice LSP progress popup did not close')
    assert(vim.deep_equal(settled(), before), label .. ': notification closure reflowed ACP')
  end

  check_progress('focused ACP')
  lua('vim.api.nvim_set_current_win(acp_layout_test.source)')
  vim.rpcrequest(child, 'nvim_input', 'i')
  wait_for(function() return vim.rpcrequest(child, 'nvim_get_mode').mode == 'i' end, 'source did not enter Insert mode')
  check_progress('inactive ACP during Insert mode')
  vim.rpcrequest(child, 'nvim_input', '<Esc>')
  wait_for(function() return vim.rpcrequest(child, 'nvim_get_mode').mode == 'n' end, 'source did not exit Insert mode')

  local before = settled()
  lua('acp_layout_test.resize_acp()')
  wait_for(function()
    local after = snapshot()
    return after.width == before.width - 8 and after.renders > before.renders and not after.linebreak
  end, 'resizing ACP did not reflow the transcript')
  lua('acp_layout_test.cleanup()')
end, debug.traceback)
pcall(vim.rpcnotify, child, 'nvim_command', 'qa!')
if vim.fn.jobwait({ child }, 2000)[1] == -1 then vim.fn.jobstop(child) end
assert(ok, result)
print('PASS: Noice LSP progress resizes without changing ACP rendering, source, cursor or viewport')
