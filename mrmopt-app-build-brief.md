# Build Brief: LLM-Powered Shiny App for `mrmopt`

A conversational media-mix planning app. A non-technical marketer uploads spend/KPI
data and, through chat, fits Bayesian response curves and optimizes budget allocation.
The LLM orchestrates; the `mrmopt` package produces every number and every plot.

- **Package:** `mrmopt` (https://github.com/bdshaff/mrmopt) — Bayesian media response
  modeling and optimization.
- **Stack:** Shiny + `bslib`, `shinychat`, `ellmer` (multi-provider), `btw` for context
  assembly, `mirai`/`promises` for async.
- **Deploy:** Posit Connect Cloud.
- **Build aid:** Claude Code.

---

## Design principles

1. **The LLM never computes.** Every quantitative claim and every plot comes from an
   `mrmopt` tool call. The model translates intent → tool calls, and tool outputs →
   plain language. If the model wants to state a number, it must have called a tool.
2. **Fit objects live in the R session, not the prompt.** They are expensive and
   stateful. Tools pass and return short IDs plus compact summaries.
3. **Uncertainty is first-class.** Posterior optimization is cheap here (~6s/200 draws),
   so the agent presents the point-estimate allocation as the recommendation and the
   posterior spread as the confidence around it.
4. **Audience is non-technical but fluent in marketing jargon.** Explain curve choices
   and diagnostics in plain terms; never force a blind Bayesian decision.

---

## Function surface to wrap as tools

| Tool | Wraps | Purpose |
|------|-------|---------|
| `inspect_data` | custom validator | Parse upload; report channels, date range, detected spend/KPI/date columns, weeks/channel. Runs first. |
| `fit_response` | `fit_response()` | Fit one channel. Args: channel, `spend`, `kpi`, `date`, `type` (6 curve types), `midpoint_range`, `ceiling_max`. Stores fit by ID. |
| `summarize_fit` | `print()`/accessors | Return params, Bayes R², spend range for a fit ID. |
| `plot_fit` | `mrm_plot()` | Response curve + AR/MR + cost-per dashboard. |
| `plot_diagnostics` | `mrm_plot_diagnostics()` | Trace plots, posterior predictive checks. |
| `compare_curves` | `mrms_plot_compare()` | Overlay competing curve types/periods. |
| `optimize_mix` | `opt_mix()` | Args: list of fit IDs, `budget`, constraints (absolute bounds, share, fixed channels), `n_weeks`, point vs. posterior mode. Stores result by ID. |
| `summarize_optimization` | `opt_summary()` / `opt_table()` | Formatted allocation, current vs. optimal deltas. |
| `plot_allocation` | `opt_plot_allocation()` | Current vs. optimal spend bars. |
| `plot_opt_curves` | `opt_plot_curves()` | Response curves with optimal spend marked. |
| `plot_returns` | `opt_plot_returns()` | Returns by channel. |
| `plot_posterior` | `opt_plot_posterior()` | Allocation uncertainty — surfaced by default. |
| `plot_comparison` | `opt_plot_comparison()` | Scenario comparison. |

Each tool: tight description, strongly typed args, input validation in the R wrapper
before the package is called, structured error returns the model can reason about and retry.

---

## Phase 0 — Foundations

- Read `AGENTS.md`, `NAMESPACE`, `man/`, and the Fitting and Optimization vignettes.
  Derive tool descriptions and valid argument ranges from them.
- Scaffold repo; `renv::init()`; pin `install_github("bdshaff/mrmopt")`.
- Confirm `mrmopt` installs and runs against built-in `mrmopt_data` (5 channels, 104 weeks).

## Phase 1 — Tool layer (no LLM yet)

- Implement every wrapper above as a plain R function with validation and structured
  returns. Build the session fit/opt registry (`fits[[id]]`, `opts[[id]]`).
- Unit-test each wrapper directly against `mrmopt_data`. This is the deterministic spine;
  it must be correct before the model touches it.

## Phase 2 — Agent layer

- Define `ellmer` tools over the Phase 1 wrappers.
- Write the system prompt (see below). Wire a basic REPL (console `chat`) — no UI yet —
  and confirm the model drives the full workflow: inspect → fit each channel → check
  diagnostics → optimize → explain.

## Phase 3 — Shiny UI

- `shinychat` conversation pane; `bslib` cards for data preview, per-channel fit +
  diagnostics, and optimization allocation/curves/posterior.
- Bridge tool calls → `reactiveVal` state → panel updates. A tool call that produces a
  plot populates the matching card.
- Use `btw` to assemble current session state (loaded data, fitted channels, last
  optimization) into model context.

## Phase 4 — Async + streaming

- Run `fit_response` and posterior `opt_mix` via `ExtendedTask` + `mirai`/`promises` so
  the UI never blocks. Stream narration. Show tool activity ("Fitting Gompertz curve for
  Paid Search…").

## Phase 5 — Providers + keys

- Provider dropdown via `ellmer` (`chat_anthropic`, `chat_openai`, `chat_google_gemini`, …)
  plus a user-key field, held in session only — never logged, never persisted.
- **Default key with strict caps:** server-side default key (Connect env var, never sent
  to client). Per-session token/request counter + global daily budget guard. On hitting
  the cap, flip to bring-your-own-key mode with copy that nudges rather than blocks.
- Qualify smaller models — tool-calling reliability varies; test the schema per provider.

## Phase 6 — Evaluation + guardrails

- Eval set built on `mrmopt_data`: assert that NL requests produce the right tool calls
  with valid args; that low Bayes R² / bad diagnostics get flagged before optimizing;
  that constraint phrasing ("keep TV ≥ 20%") maps correctly to `opt_mix` constraints.
- Guardrails: confirm budget and constraints back to the user before optimizing; bound
  optimization args; validate LLM-proposed plans against `opt_mix` constraints before display.

## Phase 7 — Deploy to Posit Connect Cloud

- `renv` snapshot; default key as env var; resource limits sized for async Bayesian fits;
  per-user session isolation; observability (log prompt, tool calls, args, returns,
  tokens, latency per turn — never keys).

---

## System prompt skeleton

- **Role:** media-mix planning assistant for marketers.
- **Workflow:** inspect → fit each channel → check diagnostics → optimize → explain.
- **Hard rules:** every number comes from a tool; never invent curve params or
  allocations; restate budget + constraints before optimizing; flag poor fits rather than
  silently optimizing on them.
- **Curve guidance:** when to suggest concave vs. S-shaped types; offer `compare_curves`
  rather than forcing a blind pick; rely on the package's scale-invariant priors
  (`midpoint_range`, `ceiling_max`) for sensible defaults.
- **Uncertainty:** present point-estimate allocation as the recommendation and posterior
  spread as confidence, in plain language.
- Keep modular and versioned.

---

## Open decisions

- Exact default-key cap (tokens vs. requests; per-session vs. per-day ceiling).
- Whether Phase 3 exposes manual controls alongside chat, or chat-only for MVP.
