library(ellmer)
library(btw)

# ---------------------------------------------------------------------------
# Optimization ("scenario planner") chat agent — separate from the modeling
# agent and the data chat. Focused toolset (optimize + opt-plots + summarize),
# grounded on each turn by injecting the fitted models, the current scenario,
# and the latest opt_table as btw context. No arbitrary code execution.
# ---------------------------------------------------------------------------

#' Create the optimization chat agent.
#'
#' @param data The uploaded data frame (closed over by make_tools()).
#' @param reg  The shared session registry (holds fits + opt results).
#' @param model Claude model to use.
#' @param prompt_path Path to the optimization system prompt.
make_opt_agent <- function(
    data,
    reg,
    model       = "claude-sonnet-4-6",
    prompt_path = file.path(getwd(), "prompts", "opt_chat_prompt.md")
) {
  system_prompt <- paste(readLines(prompt_path, warn = FALSE), collapse = "\n")

  chat <- chat_anthropic(system_prompt = system_prompt, model = model)

  # Register only the optimization-relevant tools (a focused surface).
  tools <- make_tools(data = data, registry = reg)
  keep  <- c("optimize_mix", "summarize_optimization", "plot_allocation",
             "plot_opt_curves", "plot_returns", "plot_posterior",
             "plot_comparison", "session_status")
  purrr::walk(tools[keep], function(t) chat$register_tool(t))

  # btw: let the agent describe data frames (read-only). No run_r (no code exec).
  chat$register_tools(btw_tools("env_describe_data_frame"))

  chat
}

# ---------------------------------------------------------------------------
# Assemble a compact grounding block for the optimization agent using btw's
# context helpers. Prepended to each user turn so the model always reasons over
# the real fitted models, the current scenario, and the latest allocation.
# ---------------------------------------------------------------------------
opt_context <- function(reg, latest_result = NULL, scenario = NULL) {
  parts <- character(0)

  fits <- reg$fits
  if (length(fits)) {
    fs <- do.call(rbind, lapply(names(fits), function(id) {
      f <- fits[[id]]; s <- f$summary
      ch <- if (is.null(f$channel_name) || !nzchar(f$channel_name)) id else f$channel_name
      data.frame(
        channel      = ch,
        curve        = if (is.null(f$rc_type)) NA_character_ else f$rc_type,
        bayes_r2     = if (is.null(f$R2)) NA_real_ else round(f$R2$Estimate, 3),
        weekly_spend = if (is.null(s)) NA_real_ else round(s$weekly_spend),
        stringsAsFactors = FALSE
      )
    }))
    parts <- c(parts, "## Fitted models (available for optimization)",
               paste(btw::btw_this(fs), collapse = "\n"))
  } else {
    parts <- c(parts, "## Fitted models",
               "No fitted models yet. Tell the user to fit channels on the Model tab first.")
  }

  if (!is.null(scenario) && nzchar(scenario))
    parts <- c(parts, "## Current scenario", scenario)

  if (!is.null(latest_result)) {
    tbl <- tryCatch(as.data.frame(mrmopt::opt_table(latest_result)), error = function(e) NULL)
    if (!is.null(tbl))
      parts <- c(parts, "## Latest optimization (opt_table: current vs optimal per channel + TOTAL)",
                 paste(btw::btw_this(tbl), collapse = "\n"))
  }

  if (!length(parts))
    return("No fitted models yet. Tell the user to fit channels on the Model tab first.")

  paste(parts, collapse = "\n\n")
}
