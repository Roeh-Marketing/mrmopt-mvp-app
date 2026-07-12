library(mrmopt)
library(dplyr)
library(tibble)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

.err <- function(...) list(ok = FALSE, error = paste0(...))
.ok  <- function(...) c(list(ok = TRUE), list(...))

.compact_fit_summary <- function(fit) {
  params <- tryCatch(mrm_params(fit), error = function(e) NULL)
  summ   <- tryCatch(mrm_summary(fit), error = function(e) NULL)
  list(
    params     = if (!is.null(params)) as.list(params) else NULL,
    bayes_r2   = if (!is.null(summ) && "bayes_r2" %in% names(summ)) summ$bayes_r2 else NULL,
    spend_mean = if (!is.null(summ) && "spend_mean" %in% names(summ)) summ$spend_mean else NULL
  )
}

# ---------------------------------------------------------------------------
# 1. inspect_data
# ---------------------------------------------------------------------------

#' Parse an uploaded data frame; identify channels, date range, column types.
#' Always call this first before fitting or optimizing.
inspect_data <- function(df) {
  if (!is.data.frame(df)) return(.err("Input must be a data frame"))

  errors <- character(0)

  # Detect column roles by name heuristics
  col_lower <- tolower(names(df))
  date_cols  <- names(df)[grepl("date|week|day|month|period", col_lower)]
  spend_cols <- names(df)[grepl("spend|cost|budget|investment", col_lower)]
  kpi_cols   <- names(df)[grepl("conv|kpi|revenue|sale|click|impres|return", col_lower)]
  chan_cols   <- names(df)[grepl("channel|media|tactic", col_lower)]

  if (length(date_cols)  == 0) errors <- c(errors, "No date column detected (expected name containing: date/week/day/month/period)")
  if (length(spend_cols) == 0) errors <- c(errors, "No spend column detected (expected name containing: spend/cost/budget/investment)")
  if (length(kpi_cols)   == 0) errors <- c(errors, "No KPI column detected (expected name containing: conv/kpi/revenue/sale/click)")
  if (length(chan_cols)   == 0 && !"channel" %in% col_lower) {
    errors <- c(errors, "No channel column detected (expected name containing: channel/media/tactic)")
  }

  chan_col <- if (length(chan_cols) > 0) chan_cols[1] else NULL
  channels <- if (!is.null(chan_col)) unique(as.character(df[[chan_col]])) else character(0)

  date_col  <- if (length(date_cols) > 0) date_cols[1] else NULL
  date_range <- if (!is.null(date_col) && inherits(df[[date_col]], c("Date","POSIXct"))) {
    c(as.character(min(df[[date_col]], na.rm = TRUE)),
      as.character(max(df[[date_col]], na.rm = TRUE)))
  } else NULL

  # Weeks per channel
  n_weeks <- if (!is.null(chan_col) && !is.null(date_col)) {
    df |>
      dplyr::group_by(.data[[chan_col]]) |>
      dplyr::summarise(n = dplyr::n_distinct(.data[[date_col]]), .groups = "drop") |>
      tibble::deframe()
  } else NULL

  if (length(errors) > 0 && length(channels) == 0) {
    return(.err(paste(errors, collapse = "; ")))
  }

  .ok(
    channels      = channels,
    channel_col   = chan_col,
    date_col      = date_col,
    spend_col     = if (length(spend_cols) > 0) spend_cols[1] else NULL,
    kpi_col       = if (length(kpi_cols) > 0) kpi_cols[1] else NULL,
    date_range    = date_range,
    n_rows        = nrow(df),
    n_weeks       = n_weeks,
    all_columns   = names(df),
    warnings      = errors
  )
}

# ---------------------------------------------------------------------------
# 2. fit_response
# ---------------------------------------------------------------------------

VALID_CURVE_TYPES <- c("gompertz", "logistic", "log_logistic",
                        "reflected_gompertz", "weibull", "reflected_weibull")

#' Fit a Bayesian response curve for one channel.
#' Returns fit_id on success; stores the fit object in the registry.
fit_response_tool <- function(
    channel,
    data,
    spend_col       = "spend",
    kpi_col         = "conversions",
    date_col        = "week",
    channel_col     = "channel",
    type            = "gompertz",
    midpoint_range  = c(0.1, 0.9),
    ceiling_max     = 5,
    registry        = .registry
) {
  if (!type %in% VALID_CURVE_TYPES)
    return(.err("Invalid curve type '", type, "'. Valid: ", paste(VALID_CURVE_TYPES, collapse = ", ")))
  if (!channel_col %in% names(data))
    return(.err("Channel column '", channel_col, "' not found in data"))
  if (!channel %in% unique(data[[channel_col]]))
    return(.err("Channel '", channel, "' not found. Available: ", paste(unique(data[[channel_col]]), collapse = ", ")))
  if (!spend_col %in% names(data))
    return(.err("Spend column '", spend_col, "' not found"))
  if (!kpi_col %in% names(data))
    return(.err("KPI column '", kpi_col, "' not found"))

  message("[fit_response_tool] channel='", channel, "' channel_col='", channel_col,
          "' nrow(data)=", nrow(data),
          " matching rows=", sum(data[[channel_col]] == channel, na.rm = TRUE))
  
  ch_data <- data[data[,channel_col] == channel,]

  fit <- tryCatch(
    mrmopt::fit_response(
      ch_data,
      spend          = spend_col,
      kpi            = kpi_col,
      date           = date_col,
      type           = type,
      midpoint_range = midpoint_range,
      ceiling_max    = ceiling_max,
      refresh        = 0
    ),
    error = function(e) structure(list(message = conditionMessage(e)), class = "error")
  )

  if (inherits(fit, "error"))
    return(.err("mrmopt::fit_response() failed: ", fit$message))

  id <- store_fit(new_fit_id(channel), fit, registry)
  .ok(fit_id = id, channel = channel, type = type, summary = .compact_fit_summary(fit))
}

# ---------------------------------------------------------------------------
# 3. summarize_fit
# ---------------------------------------------------------------------------

#' Return parameter estimates, Bayes R², and spend range for a fit.
summarize_fit <- function(fit_id, registry = .registry) {
  fit <- tryCatch(get_fit(fit_id, registry), error = function(e) NULL)
  if (is.null(fit)) return(.err("fit_id not found: ", fit_id))

  params <- tryCatch(mrm_params(fit),  error = function(e) NULL)
  summ   <- tryCatch(mrm_summary(fit), error = function(e) NULL)

  .ok(
    fit_id   = fit_id,
    params   = if (!is.null(params)) as.data.frame(params) else NULL,
    summary  = if (!is.null(summ))   as.data.frame(summ)   else NULL
  )
}

# ---------------------------------------------------------------------------
# 4. plot_fit
# ---------------------------------------------------------------------------

#' Generate response curve dashboard plot for a fit.
#' Returns a ggplot object (caller renders it).
plot_fit <- function(fit_id, registry = .registry) {
  fit <- tryCatch(get_fit(fit_id, registry), error = function(e) NULL)
  if (is.null(fit)) return(.err("fit_id not found: ", fit_id))

  p <- tryCatch(mrm_plot(fit), error = function(e) structure(list(message = conditionMessage(e)), class = "error"))
  if (inherits(p, "error")) return(.err("mrm_plot() failed: ", p$message))

  .ok(plot = p, fit_id = fit_id)
}

# ---------------------------------------------------------------------------
# 5. plot_diagnostics
# ---------------------------------------------------------------------------

#' Generate MCMC trace plots and posterior predictive checks for a fit.
plot_diagnostics <- function(fit_id, registry = .registry) {
  fit <- tryCatch(get_fit(fit_id, registry), error = function(e) NULL)
  if (is.null(fit)) return(.err("fit_id not found: ", fit_id))

  p <- tryCatch(mrm_plot_diagnostics(fit), error = function(e) structure(list(message = conditionMessage(e)), class = "error"))
  if (inherits(p, "error")) return(.err("mrm_plot_diagnostics() failed: ", p$message))

  .ok(plot = p, fit_id = fit_id)
}

# ---------------------------------------------------------------------------
# 6. compare_curves
# ---------------------------------------------------------------------------

#' Overlay response curves for multiple fit IDs on one plot.
compare_curves <- function(fit_ids, plot_type = "response", registry = .registry) {
  if (length(fit_ids) < 2) return(.err("compare_curves requires at least 2 fit_ids"))

  models <- tryCatch(
    setNames(lapply(fit_ids, get_fit, registry = registry), fit_ids),
    error = function(e) structure(list(message = conditionMessage(e)), class = "error")
  )
  if (inherits(models, "error")) return(.err("Failed to retrieve fits: ", models$message))

  p <- tryCatch(
    mrms_plot_compare(models, plot_type = plot_type),
    error = function(e) structure(list(message = conditionMessage(e)), class = "error")
  )
  if (inherits(p, "error")) return(.err("mrms_plot_compare() failed: ", p$message))

  .ok(plot = p, fit_ids = fit_ids)
}

# ---------------------------------------------------------------------------
# 7. optimize_mix
# ---------------------------------------------------------------------------

#' Optimize budget allocation across channels.
#' fit_ids must all be stored in the registry.
#' constraints: optional data frame with columns channel, min_spend, max_spend.
optimize_mix <- function(
    fit_ids,
    budget      = NULL,
    constraints = NULL,
    n_weeks     = 1,
    method      = "posterior",
    registry    = .registry
) {
  if (!method %in% c("point", "posterior"))
    return(.err("method must be 'point' or 'posterior'"))

  fits <- tryCatch(
    lapply(fit_ids, get_fit, registry = registry),
    error = function(e) structure(list(message = conditionMessage(e)), class = "error")
  )
  if (inherits(fits, "error")) return(.err("Failed to retrieve fits: ", fits$message))
  # Name the list by channel (opt_mix uses names as labels), falling back to the
  # fit_id slug when a fit isn't tagged with a channel name.
  ch_of <- function(f, id) {
    cn <- f$channel_name
    if (is.null(cn) || !nzchar(cn)) sub("^fit_(.*)_[0-9]{6}$", "\\1", id) else cn
  }
  names(fits) <- mapply(ch_of, fits, fit_ids, USE.NAMES = FALSE)

  result <- tryCatch(
    mrmopt::opt_mix(
      mrms        = fits,
      method      = method,
      budget      = budget,
      n_weeks     = n_weeks,
      constraints = constraints
    ),
    error = function(e) structure(list(message = conditionMessage(e)), class = "error")
  )
  if (inherits(result, "error")) return(.err("opt_mix() failed: ", result$message))

  id <- store_opt(new_opt_id(), result, registry)

  tbl <- tryCatch(opt_table(result), error = function(e) NULL)
  .ok(
    opt_id  = id,
    method  = method,
    budget  = budget,
    summary = if (!is.null(tbl)) as.data.frame(tbl) else NULL
  )
}

# ---------------------------------------------------------------------------
# 8. summarize_optimization
# ---------------------------------------------------------------------------

#' Return a formatted allocation table: current vs. optimal spend and KPI.
summarize_optimization <- function(opt_id, registry = .registry) {
  result <- tryCatch(get_opt(opt_id, registry), error = function(e) NULL)
  if (is.null(result)) return(.err("opt_id not found: ", opt_id))

  tbl <- tryCatch(opt_table(result), error = function(e) structure(list(message = conditionMessage(e)), class = "error"))
  if (inherits(tbl, "error")) return(.err("opt_table() failed: ", tbl$message))

  .ok(opt_id = opt_id, table = as.data.frame(tbl))
}

# ---------------------------------------------------------------------------
# 9–13. Optimization plot wrappers
# ---------------------------------------------------------------------------

.opt_plot <- function(opt_id, fn, fn_name, registry = .registry) {
  result <- tryCatch(get_opt(opt_id, registry), error = function(e) NULL)
  if (is.null(result)) return(.err("opt_id not found: ", opt_id))

  p <- tryCatch(fn(result), error = function(e) structure(list(message = conditionMessage(e)), class = "error"))
  if (inherits(p, "error")) return(.err(fn_name, "() failed: ", p$message))

  .ok(plot = p, opt_id = opt_id)
}

#' Current vs. optimal spend bars per channel.
plot_allocation <- function(opt_id, registry = .registry)
  .opt_plot(opt_id, opt_plot_allocation, "opt_plot_allocation", registry)

#' Response curves with current and optimal spend marked.
plot_opt_curves <- function(opt_id, registry = .registry)
  .opt_plot(opt_id, opt_plot_curves, "opt_plot_curves", registry)

#' Average and marginal return curves with spend points.
plot_returns <- function(opt_id, registry = .registry)
  .opt_plot(opt_id, opt_plot_returns, "opt_plot_returns", registry)

#' Posterior distribution of optimal spend per channel (posterior method only).
plot_posterior <- function(opt_id, registry = .registry)
  .opt_plot(opt_id, opt_plot_posterior, "opt_plot_posterior", registry)

#' Dumbbell chart: current-to-optimal shift per channel.
plot_comparison <- function(opt_id, registry = .registry)
  .opt_plot(opt_id, opt_plot_comparison, "opt_plot_comparison", registry)
