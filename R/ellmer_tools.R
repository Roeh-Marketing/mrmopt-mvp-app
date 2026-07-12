library(ellmer)
library(btw)

# ---------------------------------------------------------------------------
# Tool definitions
# Each wraps a tool_wrappers.R function. The registry is captured via closure
# when make_agent() is called with a specific registry.
# ---------------------------------------------------------------------------

make_tools <- function(data, registry) {

  tool_inspect_data <- tool(
    function() inspect_data(data),
    description = paste0(
      "Parse the loaded spend/KPI dataset. ",
      "Returns detected channels, date range, column names, weeks per channel, and any validation warnings. ",
      "ALWAYS call this first before any fitting or optimization."
    )
  )

  tool_fit_response <- tool(
    function(channel, channel_col, spend_col, kpi_col, date_col,
             type = "gompertz", midpoint_range = c(0.1, 0.9), ceiling_max = 5) {
      fit_response_tool(
        channel        = channel,
        data           = data,
        channel_col    = channel_col,
        spend_col      = spend_col,
        kpi_col        = kpi_col,
        date_col       = date_col,
        type           = type,
        midpoint_range = midpoint_range,
        ceiling_max    = ceiling_max,
        registry       = registry
      )
    },
    description = paste0(
      "Fit a Bayesian response curve for one marketing channel. ",
      "Use the column names returned by inspect_data for channel_col, spend_col, kpi_col, and date_col. ",
      "Returns a fit_id to reference in downstream tools. ",
      "Curve types: gompertz (default, asymmetric S-shape), logistic (symmetric S-shape), ",
      "log_logistic (flexible), reflected_gompertz, weibull, reflected_weibull. ",
      "Always check diagnostics after fitting."
    ),
    arguments = list(
      channel        = type_string("Channel name — must exactly match a value from inspect_data channels"),
      channel_col    = type_string("Name of the channel column — use channel_col from inspect_data"),
      spend_col      = type_string("Name of the spend column — use spend_col from inspect_data"),
      kpi_col        = type_string("Name of the KPI column — use kpi_col from inspect_data"),
      date_col       = type_string("Name of the date column — use date_col from inspect_data"),
      type           = type_enum(
        "Response curve type",
        values = c("gompertz", "logistic", "log_logistic", "reflected_gompertz", "weibull", "reflected_weibull")
      ),
      midpoint_range = type_array(
        "Two-element array [min, max] for the inflection point as fractions of the spend range, e.g. [0.1, 0.9]",
        items = type_number("bound value")
      ),
      ceiling_max    = type_number("Maximum ceiling as a multiple of the observed max KPI (default 5)")
    )
  )

  tool_summarize_fit <- tool(
    function(fit_id) summarize_fit(fit_id, registry = registry),
    description = paste0(
      "Return parameter estimates (b, c, d, e), Bayes R², and spend range for a fitted channel. ",
      "Use this to assess fit quality before optimizing. Flag Bayes R² < 0.5 to the user."
    ),
    arguments = list(
      fit_id = type_string("The fit_id returned by fit_response")
    )
  )

  tool_plot_fit <- tool(
    function(fit_id) {
      result <- plot_fit(fit_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, fit_id = fit_id, message = "Response curve dashboard plot generated.")
    },
    description = paste0(
      "Generate a 3-panel response curve dashboard for a fitted channel: ",
      "(1) response curve with credible interval, (2) absolute and marginal returns, (3) cost-per-KPI. ",
      "The plot is displayed in the app UI."
    ),
    arguments = list(
      fit_id = type_string("The fit_id returned by fit_response")
    )
  )

  tool_plot_diagnostics <- tool(
    function(fit_id) {
      result <- plot_diagnostics(fit_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, fit_id = fit_id, message = "MCMC diagnostics plot generated.")
    },
    description = paste0(
      "Generate MCMC trace plots and posterior predictive checks for a fitted channel. ",
      "Always offer this after fitting — it shows whether the Bayesian sampling converged well."
    ),
    arguments = list(
      fit_id = type_string("The fit_id returned by fit_response")
    )
  )

  tool_compare_curves <- tool(
    function(fit_ids, plot_type = "response") {
      result <- compare_curves(fit_ids, plot_type = plot_type, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, fit_ids = fit_ids, message = paste0("Comparison plot (", plot_type, ") generated."))
    },
    description = paste0(
      "Overlay response curves for multiple fitted channels or curve types on one plot. ",
      "Use to help the user choose between curve types for the same channel, ",
      "or to compare saturation shapes across channels."
    ),
    arguments = list(
      fit_ids   = type_array("Array of fit_ids to compare", items = type_string("fit_id")),
      plot_type = type_enum("Plot type", values = c("response", "return", "costper"))
    )
  )

  tool_optimize_mix <- tool(
    function(fit_ids, budget, n_weeks = 1, method = "posterior",
             constraint_channels = NULL, constraint_min_spend = NULL, constraint_max_spend = NULL) {
      constraint_df <- if (!is.null(constraint_channels)) {
        tryCatch(
          data.frame(
            channel   = constraint_channels,
            min_spend = as.numeric(constraint_min_spend),
            max_spend = as.numeric(constraint_max_spend),
            stringsAsFactors = FALSE
          ),
          error = function(e) NULL
        )
      } else NULL

      optimize_mix(
        fit_ids     = fit_ids,
        budget      = budget,
        constraints = constraint_df,
        n_weeks     = n_weeks,
        method      = method,
        registry    = registry
      )
    },
    description = paste0(
      "Optimize budget allocation across channels. ",
      "IMPORTANT: Before calling this tool, restate the budget, time horizon, constraints, and method to the user and confirm. ",
      "method='posterior' (recommended) samples 200 posterior draws to quantify allocation uncertainty (~6 seconds). ",
      "method='point' is faster but returns a single point estimate with no uncertainty. ",
      "To add per-channel spend constraints, pass parallel arrays: constraint_channels, constraint_min_spend, constraint_max_spend."
    ),
    arguments = list(
      fit_ids              = type_array("Array of fit_ids for all channels to include", items = type_string("fit_id")),
      budget               = type_number("Total budget to allocate (same currency/period as the fitted spend data)"),
      n_weeks              = type_integer("Number of weeks the budget covers (1=weekly, 4=monthly, 52=annual)"),
      method               = type_enum("Optimization method", values = c("posterior", "point")),
      constraint_channels  = type_array("Channel names with spend constraints (parallel to min/max arrays)", items = type_string("channel name")),
      constraint_min_spend = type_array("Minimum spend per constrained channel", items = type_number("min spend")),
      constraint_max_spend = type_array("Maximum spend per constrained channel", items = type_number("max spend"))
    )
  )

  tool_summarize_optimization <- tool(
    function(opt_id) summarize_optimization(opt_id, registry = registry),
    description = paste0(
      "Return a formatted table of current vs. optimal spend and KPI per channel. ",
      "Includes spend deltas ($ and %) and KPI uplift. Use this to narrate the recommendation."
    ),
    arguments = list(
      opt_id = type_string("The opt_id returned by optimize_mix")
    )
  )

  tool_plot_allocation <- tool(
    function(opt_id) {
      result <- plot_allocation(opt_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, opt_id = opt_id, message = "Allocation bar chart generated.")
    },
    description = "Generate a grouped bar chart comparing current vs. optimal spend per channel.",
    arguments   = list(opt_id = type_string("The opt_id returned by optimize_mix"))
  )

  tool_plot_opt_curves <- tool(
    function(opt_id) {
      result <- plot_opt_curves(opt_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, opt_id = opt_id, message = "Response curves with optimal spend markers generated.")
    },
    description = "Show response curves for all channels with current and optimal spend marked.",
    arguments   = list(opt_id = type_string("The opt_id returned by optimize_mix"))
  )

  tool_plot_returns <- tool(
    function(opt_id) {
      result <- plot_returns(opt_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, opt_id = opt_id, message = "Returns plot generated.")
    },
    description = "Show average and marginal return curves per channel with optimal spend markers.",
    arguments   = list(opt_id = type_string("The opt_id returned by optimize_mix"))
  )

  tool_plot_posterior <- tool(
    function(opt_id) {
      result <- plot_posterior(opt_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, opt_id = opt_id, message = "Posterior allocation uncertainty plot generated.")
    },
    description = paste0(
      "Show the posterior distribution of optimal spend per channel across 200 drawn scenarios. ",
      "Surface this by default when method='posterior' — it shows the confidence range around the recommendation."
    ),
    arguments = list(opt_id = type_string("The opt_id returned by optimize_mix (must have used method='posterior')"))
  )

  tool_plot_comparison <- tool(
    function(opt_id) {
      result <- plot_comparison(opt_id, registry = registry)
      if (!result$ok) return(result)
      list(ok = TRUE, opt_id = opt_id, message = "Current-to-optimal comparison chart generated.")
    },
    description = "Dumbbell/segment chart showing the shift from current to optimal weekly spend per channel.",
    arguments   = list(opt_id = type_string("The opt_id returned by optimize_mix"))
  )
  
  tool_session_status <- tool(
    function() {
      fits_info <- if (length(registry$fits) > 0) {
        lapply(names(registry$fits), function(id) {
          fit <- registry$fits[[id]]
          summ <- tryCatch(mrmopt::mrm_summary(fit), error = function(e) NULL)
          list(
            fit_id = id,
            channel = if (!is.null(fit$channel)) fit$channel else "unknown",
            curve_type = if (!is.null(fit$type)) fit$type else "unknown",
            bayes_r2 = if (!is.null(summ) && "bayes_r2" %in% names(summ)) 
              round(summ$bayes_r2, 3) else NULL
          )
        })
      } else {
        list()
      }
      
      opts_info <- if (length(registry$opts) > 0) {
        lapply(names(registry$opts), function(id) {
          opt <- registry$opts[[id]]
          list(
            opt_id = id,
            method = if (!is.null(opt$method)) opt$method else "unknown",
            budget = if (!is.null(opt$budget)) opt$budget else NULL
          )
        })
      } else {
        list()
      }
      
      list(
        ok = TRUE,
        n_channels_fitted = length(registry$fits),
        fitted_channels = fits_info,
        n_optimizations = length(registry$opts),
        optimizations = opts_info,
        message = sprintf(
          "Session contains %d fitted channel(s) and %d optimization(s)",
          length(registry$fits),
          length(registry$opts)
        )
      )
    },
    description = paste0(
      "Get an overview of the current session state: which channels have been fitted, ",
      "their Bayes R² scores, which optimizations have been run, and their parameters. ",
      "Call this when you need to reference previous work or when the user asks 'what have we done' or 'show me what we have'."
    )
  )

  list(
    inspect_data          = tool_inspect_data,
    fit_response          = tool_fit_response,
    summarize_fit         = tool_summarize_fit,
    plot_fit              = tool_plot_fit,
    plot_diagnostics      = tool_plot_diagnostics,
    compare_curves        = tool_compare_curves,
    optimize_mix          = tool_optimize_mix,
    summarize_optimization = tool_summarize_optimization,
    plot_allocation       = tool_plot_allocation,
    plot_opt_curves       = tool_plot_opt_curves,
    plot_returns          = tool_plot_returns,
    plot_posterior        = tool_plot_posterior,
    plot_comparison       = tool_plot_comparison,
    session_status         = tool_session_status
  )
}

# ---------------------------------------------------------------------------
# Agent factory
# ---------------------------------------------------------------------------

#' Create a configured ellmer chat agent with all mrmopt tools registered.
#' @param data The uploaded data frame (closes over it in tool definitions).
#' @param registry The session registry (default: global .registry).
#' @param api_key Anthropic API key (defaults to ANTHROPIC_API_KEY env var).
#' @param model Claude model to use.
make_agent <- function(
    data,
    registry    = .registry,
    api_key     = Sys.getenv("ANTHROPIC_API_KEY"),
    model       = "claude-sonnet-4-6",
    prompt_path = file.path(getwd(), "prompts", "system_prompt.md")
) {
  system_prompt <- paste(readLines(prompt_path, warn = FALSE), collapse = "\n")

  chat <- chat_anthropic(
    system_prompt = system_prompt,
    api_key       = api_key,
    model         = model
  )

  tools <- make_tools(data = data, registry = registry)
  purrr::walk(tools, ~ chat$register_tool(.x))
  
  chat$register_tools(btw_tools())

  chat
}
