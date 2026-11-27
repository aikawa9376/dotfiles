return {
  "nvim-lualine/lualine.nvim",
  event = "BufReadPre",
  config = function()
    local lualine = require("lualine")

    local function recording_status()
      local atom_repeat = package.loaded["atom-repeat"]
      if type(atom_repeat) == "table" and type(atom_repeat.recording_status) == "function" then
        return atom_repeat.recording_status()
      end
      return vim.fn.reg_recording() .. " recording"
    end

    vim.api.nvim_create_autocmd({ "RecordingEnter", "RecordingLeave" }, {
      group = vim.api.nvim_create_augroup("LualineRecording", { clear = true }),
      callback = function()
        vim.schedule(function()
          lualine.refresh({ place = { "statusline" } })
        end)
      end,
    })
    local multicursor_ns = vim.api.nvim_create_namespace("nvim.multicursor")

    local function multicursor_active()
      local bufnr = vim.api.nvim_get_current_buf()
      if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
        return false
      end
      return #vim.api.nvim_buf_get_extmarks(bufnr, multicursor_ns, 0, -1, { limit = 1 }) > 0
    end

    --------------------------------------------------------------------
    -- 1. Git情報非同期キャッシュ (Git Info Cache)
    --------------------------------------------------------------------
    local git_cache = {}

    local function normalize_path(path)
      if not path or path == "" then return nil end
      return vim.fn.fnamemodify(path, ":p"):gsub("/+$", "")
    end

    local function resolve_path(base_dir, path)
      if not path or path == "" then return nil end
      if path:sub(1, 1) == "/" or path:match("^%a:[/\\]") then
        return normalize_path(path)
      end
      return normalize_path(base_dir:gsub("/+$", "") .. "/" .. path)
    end

    local function dirname(path)
      if not path or path == "" then return nil end
      return vim.fn.fnamemodify(path, ":h")
    end

    local function worktree_source_root(common_dir)
      if not common_dir or common_dir == "" then return nil end

      local super_root, module_path = common_dir:match("^(.*)/%.git/modules/(.+)$")
      if super_root and module_path then
        return normalize_path(super_root .. "/" .. module_path)
      end

      if common_dir:match("/%.git$") then
        return normalize_path(dirname(common_dir))
      end

      return nil
    end

    local function project_display_name(toplevel, common_dir, is_worktree)
      local display_root = normalize_path(toplevel)
      if is_worktree then
        display_root = worktree_source_root(common_dir) or display_root
      end
      return display_root and vim.fs.basename(display_root) or nil
    end

    local function update_git_cache(bufnr)
      bufnr = bufnr or vim.api.nvim_get_current_buf()
      if not vim.api.nvim_buf_is_valid(bufnr) then return end

      local bufname = vim.api.nvim_buf_get_name(bufnr)
      local dir = normalize_path(vim.b[bufnr].git_work_tree)
      if not dir then
        if bufname == "" or bufname:match("^%a[%w+.-]*://") then
          git_cache[bufnr] = { is_git = false }
          return
        end

        dir = vim.fn.isdirectory(bufname) == 1 and bufname or vim.fn.fnamemodify(bufname, ":h")
        if vim.fn.isdirectory(dir) == 0 then dir = vim.fn.getcwd() end
      end

      -- 非同期で git 情報を取得してブロッキング（ちらつき）を回避
      local cmd = string.format("git -C %s rev-parse --is-inside-work-tree --show-toplevel --git-common-dir --abbrev-ref HEAD 2>/dev/null", vim.fn.shellescape(dir))

      vim.fn.jobstart(cmd, {
        stdout_buffered = true,
        on_stdout = function(_, data)
          if not data or #data < 4 or data[1] == "" then
            git_cache[bufnr] = { is_git = false }
          else
            local is_git = data[1] == "true"
            if not is_git then
              git_cache[bufnr] = { is_git = false }
            else
              local toplevel = normalize_path(data[2])
              local common_dir = resolve_path(dir, data[3])
              local branch = data[4]

              local is_worktree = toplevel ~= nil and toplevel:match("/%.worktree/") ~= nil
              local sync_status = ""

              -- ワークツリーの場合は同期状態を確認
              if is_worktree then
                local ok, wt = pcall(require, "git.features.worktree")
                if ok and wt and type(wt.lualine_sync_status) == "function" then
                  sync_status = wt.lualine_sync_status()
                end
              end

              git_cache[bufnr] = {
                is_git = true,
                branch = branch,
                is_worktree = is_worktree,
                project_name = project_display_name(toplevel, common_dir, is_worktree),
                repo_root = toplevel,
                sync_status = sync_status,
              }
            end
          end
          vim.schedule(function() lualine.refresh() end)
        end,
      })
    end

    -- イベントに応じてキャッシュを更新
    vim.api.nvim_create_autocmd({ "BufEnter", "FocusGained", "DirChanged" }, {
      callback = function(ev) update_git_cache(ev.buf) end,
    })

    -- バッファ削除時にキャッシュをクリア
    vim.api.nvim_create_autocmd("BufDelete", {
      callback = function(ev) git_cache[ev.buf] = nil end,
    })

    -- 追加のイベント: 保存や Git の変更でキャッシュを更新
    vim.api.nvim_create_autocmd("BufWritePost", { callback = function() update_git_cache() end })
    vim.api.nvim_create_autocmd("User", { pattern = "GitChanged", callback = function() update_git_cache() end })

    -- 起動時の初期更新
    update_git_cache()

    local overseer_symbols = {
      RUNNING = { hl = "OverseerRUNNING", icon = "󰑮 " },
      FAILURE = { hl = "OverseerFAILURE", icon = "󰅚 " },
      CANCELED = { hl = "OverseerCANCELED", icon = " " },
      SUCCESS = { hl = "OverseerSUCCESS", icon = "󰄴 " },
    }
    local overseer_status_order = { "RUNNING", "FAILURE", "CANCELED", "SUCCESS" }

    local function overseer_list_is_open()
      if not package.loaded["overseer.window"] then return false end
      local ok, window = pcall(require, "overseer.window")
      return ok and window.is_open()
    end

    local function overseer_statusline()
      if not package.loaded["overseer.task_list"] or overseer_list_is_open() then
        return ""
      end

      local ok, task_list = pcall(require, "overseer.task_list")
      if not ok then return "" end

      local counts = {}
      for _, task in ipairs(task_list.list_tasks({ unique = true, include_ephemeral = true })) do
        counts[task.status] = (counts[task.status] or 0) + 1
      end

      local parts = {}
      for _, status in ipairs(overseer_status_order) do
        local count = counts[status]
        local symbol = overseer_symbols[status]
        if count and count > 0 and symbol then
          parts[#parts + 1] = string.format("%%#%s#%s%d%%*", symbol.hl, symbol.icon, count)
        end
      end

      if #parts == 0 then return "" end
      return " " .. table.concat(parts, " ")
    end

    local function git_operation_statusline()
      local progress = package.loaded["git.features.operation_progress"]
      return progress and progress.status() or ""
    end

    local function git_operation_is_active()
      return git_operation_statusline() ~= ""
    end

    local function git_loading_statusline()
      local loading = package.loaded["git.features.loading"]
      return loading and loading.statusline() or ""
    end

    local function git_loading_is_active()
      return git_loading_statusline() ~= ""
    end

    vim.api.nvim_create_autocmd("User", {
      pattern = { "OverseerListUpdate", "OverseerListClose" },
      callback = function()
        vim.schedule(function() lualine.refresh() end)
      end,
    })

    --------------------------------------------------------------------
    -- 2. 色定義
    --------------------------------------------------------------------
    local colors = {
      bg = "none",
      fg = "#E5E9F0",
      yellow = "#ECBE7B",
      cyan = "#008080",
      darkblue = "#081633",
      green = "#98be65",
      orange = "#FF8800",
      violet = "#a9a1e1",
      magenta = "#c678dd",
      blue = "#51afef",
      red = "#ec5f67",
      multicursor = "#5fffff",
    }

    vim.api.nvim_set_hl(0, "LualineGitAdded",   { fg = colors.green,  bg = colors.bg, bold = true })
    vim.api.nvim_set_hl(0, "LualineGitChanged", { fg = colors.yellow, bg = colors.bg, bold = true })
    vim.api.nvim_set_hl(0, "LualineGitRemoved", { fg = colors.red,    bg = colors.bg, bold = true })

    local function diffview_filename()
      local lib = package.loaded["diffview.lib"]
      local view = lib and lib.get_current_view()
      -- FileEntry.path is repository-relative, including for revision/snapshot buffers.
      local entry = view and view.cur_entry
      return entry and entry.path or nil
    end

    local conditions = {
      buffer_not_empty = function() return diffview_filename() ~= nil or vim.fn.empty(vim.fn.expand("%:t")) ~= 1 end,
      hide_in_width = function() return vim.fn.winwidth(0) > 80 end,
      obsession = function() return vim.fn.winwidth(0) >= 80 and vim.fn.exists("*ObsessionStatus") == 1 end,
      project = function()
        local bufnr = vim.api.nvim_get_current_buf()
        return vim.fn.winwidth(0) > 80 and git_cache[bufnr] and git_cache[bufnr].project_name ~= nil
      end,
      check_git_workspace = function()
        local bufnr = vim.api.nvim_get_current_buf()
        return vim.fn.winwidth(0) > 80 and git_cache[bufnr] and git_cache[bufnr].is_git
      end,
      recording = function() return vim.fn.reg_recording() ~= "" end,
    }

    --------------------------------------------------------------------
    -- 3. Lualine Setup
    --------------------------------------------------------------------
    lualine.setup({
      options = {
        component_separators = "",
        section_separators = "",
        theme = {
          normal = { c = { fg = colors.fg, bg = colors.bg } },
          inactive = { c = { fg = colors.fg, bg = colors.bg } },
        },
        globalstatus = true,
      },
      sections = {
        lualine_a = {}, lualine_b = {}, lualine_y = {}, lualine_z = {},
        lualine_c = {
          {
            function()
              local mode = vim.fn.mode()
              local mode_color = {
                n = colors.red, i = colors.green, v = colors.blue, ["␖"] = colors.blue,
                V = colors.blue, c = colors.magenta, no = colors.red, s = colors.orange,
                S = colors.orange, ["␓"] = colors.orange, ic = colors.yellow,
                R = colors.violet, Rv = colors.violet, cv = colors.red, ce = colors.red,
                r = colors.cyan, rm = colors.cyan, ["r?"] = colors.cyan, ["!"] = colors.red, t = colors.red,
              }
              local is_multicursor = multicursor_active()
              local color = is_multicursor and colors.multicursor or mode_color[mode]
              vim.api.nvim_command("hi! LualineMode guifg=" .. color .. " guibg=" .. colors.bg .. " gui=bold")
              if is_multicursor then return "M_CURSOR" end
              return require("lualine.utils.mode").get_mode()
            end,
            color = "LualineMode",
            left_padding = 0,
            cond = conditions.hide_in_width,
          },
          {
            function()
              local bufnr = vim.api.nvim_get_current_buf()
              return (git_cache[bufnr] and git_cache[bufnr].branch) or ""
            end,
            icon = "",
            cond = conditions.check_git_workspace,
          },
          {
            function()
              local bufnr = vim.api.nvim_get_current_buf()
              local cache = git_cache[bufnr]
              if not cache or not cache.project_name then return "" end
              return (cache.is_worktree and "󰙅 " or " ") .. cache.project_name
            end,
            cond = conditions.project,
          },
          -- Worktree sync marker (separate component)
          {
            function()
              local bufnr = vim.api.nvim_get_current_buf()
              local status = git_cache[bufnr] and git_cache[bufnr].sync_status
              return (status and status ~= "") and (status .. " ") or ""
            end,
            cond = conditions.project,
            padding = { left = 0, right = 1 }
          },
          {
            function()
              local path = diffview_filename()
              if path then
                local icon = require("nvim-web-devicons").get_icon(vim.fs.basename(path))
                return ((icon or "") .. " " .. path):gsub("%%", "%%%%")
              end
              if vim.b.git_object then
                return (require('git.display').name(vim.api.nvim_get_current_buf()):gsub('%%', '%%%%'))
              end
              local name = vim.fn.expand("%=")
              if name == "" then return "" end
              if string.find(name, "term") then name = "TERM"
              elseif string.find(name, "defx") then name = "DEFX"
              elseif string.find(name, "vista") then name = "Symbols"
              else name = vim.fn.fnamemodify(name, ":.") end
              local icon = require("nvim-web-devicons").get_icon_by_filetype(vim.o.filetype)
              return (icon or "") .. " " .. name
            end,
            cond = conditions.buffer_not_empty,
          },
          {
            function()
              local commit_info = package.loaded["diffview_extension.commit_info"]
              return commit_info and commit_info.statusline(math.max(32, math.floor(vim.fn.winwidth(0) * 0.55))):gsub('%%', '%%%%') or ""
            end,
            icon = "",
            color = { fg = colors.yellow, bold = true },
          },
          {
            function()
              local gitsigns = vim.b.gitsigns_status_dict
              if not gitsigns then return "" end
              local parts = {}
              if gitsigns.added and gitsigns.added > 0 then parts[#parts+1] = "%#LualineGitAdded# " .. gitsigns.added .. "%*" end
              if gitsigns.changed and gitsigns.changed > 0 then parts[#parts+1] = "%#LualineGitChanged# " .. gitsigns.changed .. "%*" end
              if gitsigns.removed and gitsigns.removed > 0 then parts[#parts+1] = "%#LualineGitRemoved# " .. gitsigns.removed .. "%*" end
              return table.concat(parts, " ")
            end,
            cond = conditions.hide_in_width,
          },
          {
            git_operation_statusline,
            cond = git_operation_is_active,
            color = { fg = colors.magenta, gui = "bold" },
            padding = { left = 0, right = 1 },
          },
          {
            git_loading_statusline,
            cond = git_loading_is_active,
            color = { fg = colors.cyan },
            padding = { left = 0, right = 1 },
          },
          {
            "diagnostics",
            sources = { "nvim_diagnostic" },
            symbols = { error = " ", warn = " ", info = " " },
            color_error = colors.red,
            color_warn = colors.yellow,
            color_info = colors.cyan,
          },
          {
            function()
              local ok, conflict = pcall(require, "lazyconflict")
              return ok and conflict.statusline() or ""
            end,
            color = { fg = "#ff2f87" },
          }
        },
        lualine_x = {
          { recording_status, cond = conditions.recording, color = { fg = "#ff9e64" } },
          {
            overseer_statusline,
            cond = conditions.hide_in_width,
          },
          { "fileformat", symbols = { unix = "", dos = "", mac = "" } },
          {
            function()
              local ft = vim.o.filetype
              if ft == "" or ft == nil then return "" end
              local icon = require("nvim-web-devicons").get_icon_by_filetype(ft)
              return (icon or "") .. " " .. ft
            end,
            cond = conditions.hide_in_width,
          },
          { function() return [[ %2p%% %2l:%v]] end, cond = conditions.hide_in_width },
          {
            function()
              local clients = vim.lsp.get_clients({ bufnr = 0 })
              return next(clients) ~= nil and " " or ""
            end,
            cond = conditions.hide_in_width,
          },
          { require("lazyagent").statusline },
          { function() return vim.fn.ObsessionStatus("", "") end, cond = conditions.obsession },
        },
      },
      inactive_sections = {
        lualine_a = {
          {
            function()
              local path = diffview_filename()
              if path then
                local icon = require("nvim-web-devicons").get_icon(vim.fs.basename(path))
                return ((icon or "") .. " " .. path):gsub("%%", "%%%%")
              end
              if vim.b.git_object then
                return (require('git.display').name(vim.api.nvim_get_current_buf()):gsub('%%', '%%%%'))
              end
              local name = vim.fn.expand("%=")
              if name == "" then return "" end
              local icon = require("nvim-web-devicons").get_icon_by_filetype(vim.o.filetype)
              return (icon or "") .. " " .. vim.fn.fnamemodify(name, ":.")
            end,
            cond = conditions.buffer_not_empty,
          },
          {
            git_operation_statusline,
            cond = git_operation_is_active,
            color = { fg = colors.magenta, gui = "bold" },
            padding = { left = 0, right = 1 },
          },
          {
            git_loading_statusline,
            cond = git_loading_is_active,
            color = { fg = colors.cyan },
            padding = { left = 0, right = 1 },
          },
        },
        lualine_b = {}, lualine_c = {}, lualine_x = {}, lualine_y = {}, lualine_z = {},
      },
    })
  end,
}
