local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = vim.fn.fnamemodify(vim.fs.dirname(vim.fs.dirname(source)), ":p")

vim.opt.runtimepath:prepend(root)
package.path = table.concat({
  root .. "/?.lua",
  root .. "/?/init.lua",
  package.path,
}, ";")

local suites = {
  "tests.util_spec",
  "tests.watch_spec",
  "tests.window_spec",
  "tests.keymaps_spec",
  "tests.menu_spec",
  "tests.image_preview_spec",
  "tests.image_picker_spec",
  "tests.image_attachment_spec",
  "tests.screenshot_spec",
  "tests.image_actions_spec",
  "tests.transforms_spec",
  "tests.notes_spec",
  "tests.note_review_spec",
  "tests.note_status_spec",
  "tests.notes_session_spec",
  "tests.teams_spec",
  "tests.project_spec",
  "tests.installer_spec",
  "tests.acp.client_contract",
  "tests.acp.session_activation_spec",
  "tests.acp.fake_agent_activation_spec",
  "tests.acp.session_hydrator_spec",
  "tests.acp.cancellation_spec",
  "tests.acp.shutdown_spec",
  "tests.acp.path_guard_spec",
  "tests.acp.read_only_guard_spec",
  "tests.acp.file_writer_spec",
  "tests.acp.host_filesystem_spec",
  "tests.acp.terminals_spec",
  "tests.acp.mobile_security_spec",
  "tests.acp.mobile_server_spec",
  "tests.acp.message_stream_spec",
  "tests.acp.conversation_summary_spec",
  "tests.acp.content_blocks_spec",
  "tests.acp.context_item_spec",
  "tests.acp.prompt_blocks_spec",
  "tests.acp.completion_spec",
  "tests.acp.config_restore_spec",
  "tests.acp.local_commands_spec",
  "tests.acp.prompt_queue_spec",
  "tests.acp.text_ref_spec",
  "tests.acp.thread_search_spec",
  "tests.acp.thread_export_spec",
  "tests.acp.notifications_spec",
  "tests.acp.cockpit_spec",
  "tests.acp.cockpit_search_spec",
  "tests.acp.cockpit_diff_spec",
  "tests.acp.cockpit_query_spec",
  "tests.acp.cockpit_views_spec",
  "tests.acp.cockpit_activity_spec",
  "tests.acp.cockpit_insights_spec",
  "tests.acp.account_usage_spec",
  "tests.acp.cockpit_attention_spec",
  "tests.acp.cockpit_review_spec",
  "tests.acp.cockpit_review_backend_spec",
  "tests.acp.editor_registry_spec",
  "tests.acp.agentmux_spec",
  "tests.acp.worktree_spec",
  "tests.acp.worktree_test_spec",
  "tests.acp.workspace_fingerprint_spec",
  "tests.acp.registry_spec",
  "tests.acp.mcp_servers_spec",
  "tests.acp.mcp_integration_spec",
  "tests.acp.mcp_transport_spec",
  "tests.acp.permission_store_spec",
  "tests.acp.ui_queue_spec",
  "tests.acp.elicitation_spec",
  "tests.acp.extensions_spec",
  "tests.acp.session_failure_spec",
  "tests.acp.protocol_log_spec",
  "tests.acp.replay_spec",
  "tests.acp.v2_adapter_spec",
  "tests.acp.diff_spec",
  "tests.acp.view_diff_spec",
  "tests.acp.view_viewport_spec",
  "tests.acp.markdown_rendering_spec",
  "tests.acp.renderer_layout_spec",
  "tests.acp.markdown_node_spec",
  "tests.acp.transcript_preview_spec",
  "tests.acp.header_tail_spec",
  "tests.acp.highlighter_spec",
  "tests.acp.parser_gc_spec",
  "tests.acp.sections_spec",
  "tests.acp.compaction_spec",
  "tests.acp.updates_spec",
  "tests.acp.conversation_filter_spec",
  "tests.acp.view_footer_spec",
  "tests.acp.footer_layout_spec",
  "tests.acp.footer_animation_spec",
  "tests.acp.view_follow_spec",
  "tests.acp.image_follow_spec",
  "tests.acp.smooth_scroll_spec",
  "tests.acp.redraw_spec",
  "tests.acp.view_lifecycle_spec",
  "tests.acp.lifecycle_stress_spec",
  "tests.acp.thread_store_spec",
  "tests.acp.thread_store_cache_spec",
  "tests.acp.workspace_snapshot_spec",
  "tests.acp.blob_store_spec",
  "tests.acp.blob_gc_spec",
  "tests.acp.change_review_spec",
  "tests.acp.git_review_spec",
  "tests.acp.review_feedback_spec",
  "tests.acp.change_apply_spec",
  "tests.acp.follow_spec",
  "tests.acp.turn_journal_spec",
  "tests.acp.structured_history_spec",
  "tests.acp.backend_thread_spec",
  "tests.acp.session_identity_spec",
  "tests.acp.native_restart_spec",
  "tests.acp.session_launch_spec",
  "tests.acp.thread_actions_spec",
  "tests.agent_spec",
  "tests.agent_comms_spec",
  "tests.agent_bridge_spec",
  "tests.nvim_bridge_spec",
  "tests.session_lifecycle_spec",
  "tests.status_spec",
  "tests.status_animation_spec",
}

local failures = {}
for _, name in ipairs(suites) do
  local ok, suite_or_error = pcall(require, name)
  if not ok then
    failures[#failures + 1] = name .. ": " .. tostring(suite_or_error)
  else
    local suite_ok, suite_error = xpcall(suite_or_error.run, debug.traceback)
    if not suite_ok then
      failures[#failures + 1] = name .. ":\n" .. tostring(suite_error)
    else
      print("ok - " .. name)
    end
  end
end

if #failures > 0 then
  error(table.concat(failures, "\n\n"), 0)
end

print(string.format("all %d suite(s) passed", #suites))
