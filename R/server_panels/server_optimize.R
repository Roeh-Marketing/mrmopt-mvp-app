library(shiny)
library(bslib)
library(shinychat)
library(reactable)
library(scales)

# ---------------------------------------------------------------------------
# Optimize-tab server: fixed-budget scenario planning over the fitted curves.
# Reads fits from the shared registry, runs opt_mix synchronously (with a
# progress bar), renders the allocation table + KPIs + opt plots, and hosts the
# separate btw-grounded optimization agent.
# ---------------------------------------------------------------------------
server_optimize <- function(input, output, session, app_data, std_data, shared) {

  session_fits <- shared$fits
  session_opts <- shared$opts
  reg          <- shared$reg

  opt_slug <- function(x) gsub("[^A-Za-z0-9]+", "_", x)

  # channel -> fit_ids (only channels that have at least one fit)
  fits_by_channel <- reactive({
    fits <- session_fits()
    if (!length(fits)) return(list())
    chs <- vapply(names(fits), function(id) {
      f <- fits[[id]]
      if (is.null(f$channel_name) || !nzchar(f$channel_name)) id else f$channel_name
    }, character(1))
    split(names(fits), chs)
  })

  # the chosen fit per channel -> named list channel -> mrmfit
  chosen_fits <- reactive({
    fbc <- fits_by_channel(); req(length(fbc) > 0)
    sel <- lapply(names(fbc), function(ch) {
      id <- input[[paste0("optfit_", opt_slug(ch))]]
      if (is.null(id) || !id %in% fbc[[ch]]) id <- fbc[[ch]][1]
      session_fits()[[id]]
    })
    names(sel) <- names(fbc)
    sel[!vapply(sel, is.null, logical(1))]
  })

  current_weekly <- function(cf) vapply(cf, function(f) f$summary$weekly_spend, numeric(1))

  latest_opt <- reactive({ o <- session_opts(); if (length(o)) o[[length(o)]] else NULL })

  # --- sidebar dynamic UI ---------------------------------------------
  output$opt_prereq <- renderUI({
    if (!length(session_fits()))
      tags$p(class = "small text-warning",
             icon("triangle-exclamation"), " Fit models on the Model tab first.")
    else NULL
  })

  output$opt_channel_fits <- renderUI({
    fbc <- fits_by_channel()
    if (!length(fbc)) return(NULL)
    tagList(
      tags$small(class = "text-muted", "Model per channel"),
      lapply(names(fbc), function(ch) {
        ids  <- fbc[[ch]]
        labs <- vapply(ids, function(id) {
          f <- session_fits()[[id]]
          r2 <- if (!is.null(f$R2)) sprintf(" (R² %.2f)", f$R2$Estimate) else ""
          paste0(f$rc_type, r2)
        }, character(1))
        r2s <- vapply(ids, function(id) {
          f <- session_fits()[[id]]; if (!is.null(f$R2)) f$R2$Estimate else -Inf
        }, numeric(1))
        selectInput(paste0("optfit_", opt_slug(ch)), ch,
                    choices = setNames(ids, labs), selected = ids[which.max(r2s)])
      })
    )
  })

  output$opt_channel_constraints <- renderUI({
    cf <- chosen_fits(); req(length(cf) > 0)
    tagList(lapply(names(cf), function(ch) {
      sl <- opt_slug(ch)
      div(class = "border rounded p-2 mb-2",
        tags$small(class = "fw-bold", ch),
        div(class = "d-flex gap-2",
          numericInput(paste0("optmin_", sl), "min $", value = NA, min = 0, width = "50%"),
          numericInput(paste0("optmax_", sl), "max $", value = NA, min = 0, width = "50%")),
        checkboxInput(paste0("optlock_", sl), "Lock at current spend", value = FALSE))
    }))
  })

  # default the budget field to current total once fits exist
  observeEvent(chosen_fits(), {
    if (is.null(input$opt_budget) || is.na(input$opt_budget)) {
      cur <- sum(current_weekly(chosen_fits()))
      updateNumericInput(session, "opt_budget",
                         value = round(cur * as.numeric(input$opt_nweeks %||% 1)))
    }
  })

  # --- constraint construction ----------------------------------------
  build_constraints <- function() {
    if (identical(input$opt_constraint_mode, "auto")) return(NULL)
    cf  <- chosen_fits(); chs <- names(cf)
    cur <- current_weekly(cf)
    pct <- (input$opt_pct %||% 30) / 100
    lo  <- cur * (1 - pct); hi <- cur * (1 + pct)
    for (i in seq_along(chs)) {
      sl   <- opt_slug(chs[i])
      omin <- input[[paste0("optmin_", sl)]]
      omax <- input[[paste0("optmax_", sl)]]
      lock <- isTRUE(input[[paste0("optlock_", sl)]])
      if (!is.null(omin) && !is.na(omin)) lo[i] <- omin
      if (!is.null(omax) && !is.na(omax)) hi[i] <- omax
      if (lock) { lo[i] <- cur[i]; hi[i] <- cur[i] }
    }
    data.frame(channel = chs, min_spend = lo, max_spend = hi, stringsAsFactors = FALSE)
  }

  # --- run scenario (synchronous, with progress) ----------------------
  observeEvent(input$run_scenario, {
    cf <- chosen_fits()
    if (!length(cf)) {
      showNotification("Fit at least one channel on the Model tab first.", type = "warning")
      return()
    }
    budget <- if (isTRUE(input$opt_use_current)) NULL else input$opt_budget
    nweeks <- as.numeric(input$opt_nweeks)
    constr <- build_constraints()
    withProgress(message = "Optimizing…", value = 0.4, {
      res <- tryCatch(
        mrmopt::opt_mix(mrms = cf, method = input$opt_method, budget = budget,
                        n_weeks = nweeks, constraints = constr, verbose = FALSE),
        error = function(e) e
      )
      if (inherits(res, "error")) {
        showNotification(paste("Optimization failed:", conditionMessage(res)),
                         type = "error", duration = 8)
      } else {
        shared$store_opt(new_opt_id(), res)
        showNotification("Scenario optimized.", type = "message")
      }
    })
  })

  # --- KPI value boxes / empty states ---------------------------------
  output$opt_kpi_cards <- renderUI({
    if (!length(session_fits()))
      return(div(class = "text-center text-muted py-5",
        icon("wand-magic-sparkles", class = "fa-2x mb-3"),
        tags$h5("No fitted models", class = "text-muted"),
        tags$p("Fit channels on the ", tags$b("Model"), " tab, then plan a scenario here.")))
    res <- latest_opt()
    if (is.null(res))
      return(div(class = "text-center text-muted py-5",
        icon("sliders", class = "fa-2x mb-3"),
        tags$h5("No scenario run yet", class = "text-muted"),
        tags$p("Set a budget and constraints in the sidebar, then click ", tags$b("Run scenario"), ".")))
    tb  <- as.data.frame(mrmopt::opt_table(res))
    tot <- tb[tb$channel == "TOTAL", ]
    bi  <- res$budget_info
    vb <- function(title, value, ic, theme = "primary")
      value_box(title = title, value = value, showcase = icon(ic), theme = theme)
    layout_columns(
      fill = FALSE, col_widths = c(3, 3, 3, 3),
      vb("Budget",          scales::dollar(bi$total_budget, accuracy = 1), "sack-dollar"),
      vb("Optimal KPI / wk", scales::comma(round(tot$optimal_kpi)),        "bullseye"),
      vb("KPI uplift",      sprintf("%+.1f%%", tot$kpi_delta_pct * 100),   "arrow-trend-up", theme = "success"),
      vb("Avg cost / KPI",  scales::dollar(tot$optimal_cp, accuracy = 0.01), "tag")
    )
  })

  # --- allocation reactable (per-channel rows + TOTAL footer) ---------
  output$opt_alloc_table <- renderReactable({
    res <- latest_opt(); req(!is.null(res))
    tb  <- as.data.frame(mrmopt::opt_table(res))
    tot <- tb[tb$channel == "TOTAL", ]
    cols <- c("channel", "current_spend", "optimal_spend", "spend_delta_pct",
              "current_kpi", "optimal_kpi", "kpi_delta_pct", "optimal_cp", "spend_share_shift")
    d <- tb[tb$channel != "TOTAL", cols]
    reactable(
      d, sortable = TRUE, striped = TRUE, highlight = TRUE, compact = TRUE,
      defaultColDef = colDef(align = "right"),
      columns = list(
        channel = colDef(name = "Channel", align = "left", minWidth = 120, footer = "TOTAL"),
        current_spend = colDef(name = "Current $",
          format = colFormat(prefix = "$", separators = TRUE, digits = 0),
          footer = scales::dollar(tot$current_spend, accuracy = 1)),
        optimal_spend = colDef(name = "Optimal $",
          format = colFormat(prefix = "$", separators = TRUE, digits = 0),
          footer = scales::dollar(tot$optimal_spend, accuracy = 1)),
        spend_delta_pct = colDef(name = "Δ spend", format = colFormat(percent = TRUE, digits = 1),
          footer = sprintf("%+.1f%%", tot$spend_delta_pct * 100)),
        current_kpi = colDef(name = "Current KPI", format = colFormat(separators = TRUE, digits = 0),
          footer = scales::comma(round(tot$current_kpi))),
        optimal_kpi = colDef(name = "Optimal KPI", format = colFormat(separators = TRUE, digits = 0),
          footer = scales::comma(round(tot$optimal_kpi))),
        kpi_delta_pct = colDef(name = "Δ KPI", format = colFormat(percent = TRUE, digits = 1),
          footer = sprintf("%+.1f%%", tot$kpi_delta_pct * 100)),
        optimal_cp = colDef(name = "Opt cost/KPI",
          format = colFormat(prefix = "$", separators = TRUE, digits = 2),
          footer = scales::dollar(tot$optimal_cp, accuracy = 0.01)),
        spend_share_shift = colDef(name = "Share shift", format = colFormat(percent = TRUE, digits = 1),
          footer = "")
      ),
      theme = roeh_reactable_theme(), defaultPageSize = 8
    )
  })

  # --- scenario plots --------------------------------------------------
  output$oplot_allocation <- renderPlot({ res <- latest_opt(); req(!is.null(res)); mrmopt::opt_plot_allocation(res) })
  output$oplot_comparison <- renderPlot({ res <- latest_opt(); req(!is.null(res)); mrmopt::opt_plot_comparison(res) })
  output$oplot_curves     <- renderPlot({ res <- latest_opt(); req(!is.null(res)); mrmopt::opt_plot_curves(res) })
  output$oplot_returns    <- renderPlot({ res <- latest_opt(); req(!is.null(res)); mrmopt::opt_plot_returns(res) })
  output$oplot_posterior  <- renderPlot({
    res <- latest_opt()
    validate(need(!is.null(res), "Run a scenario first."))
    validate(need(identical(res$method, "posterior"),
                  "Uncertainty is available for the Posterior method only. Re-run with method = Posterior."))
    mrmopt::opt_plot_posterior(res)
  })

  # --- btw-grounded optimization agent + chat -------------------------
  opt_agent <- reactiveVal(NULL)

  observeEvent(app_data(), {
    if (nzchar(Sys.getenv("ANTHROPIC_API_KEY"))) {
      a <- tryCatch(make_opt_agent(data = app_data(), reg = reg), error = function(e) {
        showNotification(paste("Could not start scenario chat:", e$message), type = "warning")
        NULL
      })
      opt_agent(a)
    }
  }, priority = -10)

  scenario_text <- reactive({
    nweeks <- as.numeric(input$opt_nweeks %||% 1)
    budget <- if (isTRUE(input$opt_use_current)) "current total weekly spend"
              else paste0("$", format(input$opt_budget %||% 0, big.mark = ","))
    cm <- input$opt_constraint_mode %||% "auto"
    constr <- if (identical(cm, "custom"))
      paste0("custom: ±", input$opt_pct %||% 30, "% from current spend (with any per-channel overrides/locks)")
      else "auto (engine-derived bounds)"
    paste0("Budget: ", budget, " over ", nweeks, " week(s). Method: ",
           input$opt_method %||% "point", ". Constraints: ", constr, ".")
  })

  observeEvent(input$opt_chat_user_input, {
    a <- opt_agent()
    if (is.null(a)) {
      chat_append("opt_chat", "Load data and fit models first, then I can help plan scenarios.")
      return()
    }
    ctx <- opt_context(reg, latest_opt(), scenario_text())
    msg <- paste0(ctx, "\n\n---\nUser: ", input$opt_chat_user_input)
    response <- a$stream_async(msg)
    chat_append("opt_chat", response)
  })
}
