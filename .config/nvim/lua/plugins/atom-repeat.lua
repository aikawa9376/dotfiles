return {
  "aikawa9376/atom-repeat.nvim",
  keys = {
    { ".", "<Plug>(AtomRepeatDot)", mode = "n", remap = true, silent = true, desc = "Repeat the last change" },
    {
      "@",
      function()
        local atom_repeat = require("atom-repeat")
        if atom_repeat.toggle_recording then
          atom_repeat.toggle_recording()
        else
          vim.notify("Update atom-repeat.nvim to toggle recording", vim.log.levels.WARN)
        end
      end,
      mode = "n",
      desc = "Toggle Atom recording",
    },
    {
      "@@",
      function()
        local atom_repeat = require("atom-repeat")
        if atom_repeat.replay_temporary then
          atom_repeat.replay_temporary()
        else
          local count = vim.v.count
          vim.api.nvim_feedkeys((count > 0 and tostring(count) or "") .. "@@", "ni", false)
        end
      end,
      mode = "n",
      desc = "Replay temporary Atom recording or last macro",
    },
  },
  cmd = {
    "AtomHistory",
    "AtomHistoryClear",
    "AtomRemember",
    "AtomRecordStart",
    "AtomRecordEnd",
    "AtomRecordCancel",
    "AtomReplay",
    "AtomReplayLast",
    "AtomReplaySelect",
    "AtomReplayClear",
  },
  config = function()
    require("atom-repeat").setup({
      dot = { join_delete_insert = true },
    })
  end,
}
