# NEED_IMPLEMENT — engine work required in the `mrmopt` package

This app's **Optimize** tab targets the functionality of Google's
[Meridian scenario planner](https://developers.google.com/meridian/docs/scenario-planning/meridian-scenario-planner).
Meridian supports two families of scenarios; the mrmopt engine currently supports only the first.

## Supported today (fixed budget)
`opt_mix(mrms, budget, n_weeks, constraints, method)` maximizes total KPI for a **given budget**
under per-channel constraints (min/max spend, min/max share, fixed channels). The Optimize tab is
built on this.

## Not yet supported — needs new code in `mrmopt` (repo: `/Users/bendenisshaffer/Documents/GitHub/mrmopt`)

Meridian's **flexible budget** scenarios:

1. **Target total ROI** — find the budget/allocation that maximizes incremental outcome while
   keeping overall ROI ≥ a target. The budget is an *output*, not an input.
2. **Target channel mROI** — set each channel's spend to the point where its **marginal ROI** hits a
   target threshold (i.e. stop spending on a channel once the next dollar returns less than the bar).

### Why the current engine can't do it
`opt_mix` solves a **fixed-budget equality constraint** (`sum(x) == weekly_budget`) maximizing KPI
(see `opt_mix_point` / `opt_mix_posterior` in `R/opt_mix.R`). Target-ROI/mROI instead require:
- a **free total budget** (drop the sum-equality constraint), and
- an **objective/constraint on ROI or marginal ROI**, using each curve's marginal-return function
  (the machinery already exists — `mrm_plot_return` / the return curves — but isn't wired into the
  optimizer as a stopping rule).

### Suggested API
Extend `opt_mix()` with an `objective` beyond `"max_kpi"`:
- `objective = "target_roi"`, `target_roi = <x>` → maximize incremental KPI s.t. total ROI ≥ target.
- `objective = "target_mroi"`, `target_mroi = <x>` → per-channel spend where marginal ROI == target.

Then the Optimize tab adds a "Budget type: Fixed | Target ROI | Target mROI" control and the
corresponding target inputs, and reuses the same results table/plots.

## App-side follow-ups (smaller)
- Chat-initiated fits on the Model tab still block (~52s); route the agent's `fit_response` tool
  through the same `ExtendedTask` as the manual Fit buttons.
- Before any public deploy, address the `btw_tool_run_r` sandboxing risk (see CAUTION.md).
