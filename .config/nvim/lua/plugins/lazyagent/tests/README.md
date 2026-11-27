# LazyAgent tests

The reproducible ACP performance harness is documented in [bench/README.md](bench/README.md). It is intentionally excluded from `tests/run.lua` and writes only to an explicit `LAZYAGENT_BENCH_OUT` path.

The credential-sensitive real-provider harness is separately documented in [e2e/README.md](e2e/README.md). It defaults to dry-run, is excluded from the unit suite, and requires explicit provider and authorization gates before spawning anything except the deterministic fake agent.

Run the headless contract suite from the plugin root:

```sh
nvim --headless --clean -u NONE -l tests/run.lua
```

The suite count is intentionally not fixed. Every new suite must be registered in `tests/run.lua`
so this command remains the complete contract run.

For the installed Inkstone/Noice integration, run from the dotfiles root:

```sh
nvim --headless --clean -u NONE -l .config/nvim/tests/noice_acp_layout.lua
```

This separate test uses the installed renderers, Nui and Markdown parser in an
isolated attached UI. It sends LSP progress events through Noice and verifies
that the popup really resizes during updates. It checks ACP decorations, render
count, source tick, wrapped height, cursor and viewport with the transcript
focused and while typing in the neighboring window. It also checks dismissal
and reflow after resizing the ACP window itself.

`tests/acp/fake_agent.lua` runs as a real child process over stdio. The suite intentionally exercises
fragmented and batched JSON-RPC messages, unknown updates, host requests, capability negotiation,
request timeout/cancellation, session lifecycle methods, and process teardown without requiring a
real ACP provider or external test framework.

`tests/acp/shutdown_spec.lua` starts separate Neovim processes and executes real
`:qa!` commands. It covers empty, idle, hidden and busy ACP sessions, a provider
that ignores graceful close and SIGTERM, stalled agentmux withdrawal, and
stalled Git status/blob reads (including a pending journal preview). In this
dotfiles checkout it also exercises the adjacent resession configuration's
branch lookup. The Unix fixtures use Git, a POSIX shell and LuaJIT FFI; no real
provider or user session is stopped. Assertions cover process exit, released
owners, durable session removal, and truthful journal errors after a timeout.
