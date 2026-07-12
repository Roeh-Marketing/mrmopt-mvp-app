# ⚠️ CAUTION — address before any non-local deployment

## The Data-tab chat runs arbitrary R via `btw_tool_run_r`

The data-exploration chat (`R/data_chat.R` → `make_data_agent()`) enables btw's run-R
tool (`options(btw.run_r.enabled = TRUE)` in `app.R`). This lets the LLM answer data
questions by writing and executing dplyr — but the tool `eval()`s **arbitrary,
model-written R in the global environment, unsandboxed, with no human approval step.**

"Answer a spend question" and "read a secret / delete a file / call out to the network"
are the *same capability* to this tool; only the prompt steers it toward the benign one.

### Why it's OK right now
Local / single-user / MVP: one trusted user, no other tenants' data, and the blast
radius is your own machine (where the model already runs with your privileges). Fine to
keep as-is during development.

### When it becomes dangerous
- The app is exposed to **untrusted users**.
- It runs in a **shared / multi-session R process** — this is how Posit Connect serves
  users, so one session's `run_r` could read another session's uploaded data.
- It processes **data from untrusted sources**.

### Concrete threats
- **Secret exfiltration** — `Sys.getenv("ANTHROPIC_API_KEY")` is reachable; a leak means
  someone runs up your Anthropic bill.
- **Filesystem** — read / modify / delete anything the R process can touch (app source,
  other users' uploads, config).
- **Network** — pull in a payload or POST your data out.
- **DoS / cost** — infinite loops, huge allocations, `system()` calls.
- **Prompt injection via uploaded data** — a crafted channel name or cell (or a chat
  message) can steer the model into running attacker-chosen code, because the code is
  executed unreviewed. The uploaded CSV is itself an attack surface.
- **Cross-session leakage** — global-env side effects persist across turns and, on a
  shared process, across sessions.

### TODO before deploy (choose per exposure level)
- [ ] Replace `run_r` with a **scoped query tool**: eval in a restricted child environment
      whose parent holds only the data frame + a dplyr/tidyr allow-list, so `system`,
      `unlink`, `Sys.getenv`, etc. don't even resolve.
- [ ] Or keep `run_r` but run it in a **locked-down subprocess** (a `callr` / `mirai`
      worker with secrets stripped from its env, no network, read-only FS, time/memory caps).
- [ ] Keep the **API key out of the tool-reachable environment**; inject it out-of-band.
- [ ] **Per-session process isolation** on Posit Connect.
- [ ] Simplest fallback: set `btw.run_r.enabled = FALSE` for untrusted users so the chat
      runs in describe-only mode.

### Where this lives
- `app.R` — `options(btw.run_r.enabled = TRUE)`
- `R/data_chat.R` — `make_data_agent()` registers `btw_tools("env_describe_data_frame", "run_r")`
- `prompts/data_chat_prompt.md` — the chat's system prompt
