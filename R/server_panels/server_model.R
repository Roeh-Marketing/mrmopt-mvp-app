library(shiny)
library(bslib)
library(shinychat)
library(reactable)
library(mirai)
library(dplyr)
library(ggplot2)

# ---------------------------------------------------------------------------
# Model-tab server: fit Bayesian response curves per channel (async, via a
# mirai worker pool), summarize fits, and drive per-fit detail plots. Also
# hosts the modeling assistant chat (the existing make_agent()).
#
# `app_data` is the shared upload; `std_data` is the shared standardized frame
# (channel / week / spend / conversions) from app_server.
# Shared helpers live in R/app_helpers.R.
# ---------------------------------------------------------------------------
server_model <- function(input, output, session, app_data, std_data, shared) {

  # --- shared session state (fit/opt registry lives in app_server) ------
  session_fits <- shared$fits
  session_opts <- shared$opts
  fit_ids_log  <- shared$fit_ids_log
  opt_ids_log  <- shared$opt_ids_log
  reg          <- shared$reg
  agent        <- reactiveVal(NULL)

  # Async fit queue
  fit_queue <- reactiveVal(list())   # pending: list(channel=, type=, mr=, cm=, fm=)
  in_flight <- reactiveVal(NULL)     # the item currently fitting

  # fit_id -> "channel" label (fit objects don't carry the marketing channel name)
  fit_channel_of <- function(f, id) {
    f$channel_name %||% sub("^fit_(.*)_[0-9]{6}$", "\\1", id)
  }
  fit_label_of <- function(f, id) paste0(fit_channel_of(f, id), " — ", f$rc_type %||% "?")

  # --- (re)build the modeling agent when data (re)loads ----------------
  # The shared fit/opt registry + store_fit/store_opt overrides are reset in
  # app_server (R/server.R); here we only (re)create the modeling agent.
  observeEvent(app_data(), {
    df <- app_data(); req(df)
    if (nzchar(Sys.getenv("ANTHROPIC_API_KEY"))) {
      a <- tryCatch(make_agent(data = df, registry = reg), error = function(e) {
        showNotification(paste("Could not create modeling agent:", e$message), type = "error")
        NULL
      })
      agent(a)
    }
  }, priority = -10)

  # keep the channel picker in sync with the data
  observeEvent(std_data(), {
    chans <- sort(unique(std_data()$channel))
    updateSelectizeInput(session, "fit_channel_sel", choices = chans,
                         selected = if (length(chans)) chans[1] else NULL)
  })

  # --- async fitting ---------------------------------------------------
  fit_task <- ExtendedTask$new(function(df, type, mr, cm, fm) {
    mirai::mirai(
      mrmopt::fit_response(
        df, spend = "spend", kpi = "conversions", date = "week",
        type = type, midpoint_range = mr, ceiling_max = cm, floor_min = fm,
        refresh = 0
      ),
      df = df, type = type, mr = mr, cm = cm, fm = fm
    )
  }) |> bslib::bind_task_button("fit_channel")

  channel_frame <- function(ch) {
    d <- dplyr::filter(std_data(), channel == ch)
    as.data.frame(d[, c("week", "spend", "conversions")])
  }

  start_next <- function() {
    if (!is.null(in_flight())) return(invisible())      # already running
    q <- fit_queue()
    if (length(q) == 0) return(invisible())
    item <- q[[1]]; fit_queue(q[-1]); in_flight(item)
    showNotification(sprintf("Fitting %s for %s…", item$type, item$channel),
                     id = "fit_notify", duration = NULL, type = "message")
    fit_task$invoke(df = channel_frame(item$channel), type = item$type,
                    mr = item$mr, cm = item$cm, fm = item$fm)
  }

  enqueue <- function(items) { fit_queue(c(fit_queue(), items)); start_next() }

  current_priors <- function() list(
    mr = input$prior_midpoint, cm = input$prior_ceiling, fm = input$prior_floor
  )

  observeEvent(input$fit_channel, {
    req(input$fit_channel_sel)
    p <- current_priors()
    enqueue(list(list(channel = input$fit_channel_sel, type = input$fit_curve_type,
                      mr = p$mr, cm = p$cm, fm = p$fm)))
  })

  observeEvent(input$fit_all, {
    req(app_data())
    chans <- sort(unique(std_data()$channel)); req(length(chans) > 0)
    p <- current_priors()
    enqueue(lapply(chans, function(ch) list(channel = ch, type = input$fit_curve_type,
                                            mr = p$mr, cm = p$cm, fm = p$fm)))
  })

  observeEvent(fit_task$status(), {
    st <- fit_task$status()
    if (st == "success") {
      removeNotification("fit_notify")
      fit  <- fit_task$result()
      item <- in_flight()
      if (!is.null(fit) && !is.null(item)) {
        fit$channel_name <- item$channel
        id <- shared$store_fit(new_fit_id(item$channel), fit)
        r2 <- if (!is.null(fit$R2)) fit$R2$Estimate else NA_real_
        showNotification(sprintf("Fitted %s (%s) — R² %.2f", item$channel, item$type, r2),
                         type = "message")
      }
      in_flight(NULL); start_next()
    } else if (st == "error") {
      removeNotification("fit_notify")
      msg <- tryCatch({ fit_task$result(); "unknown error" },
                      error = function(e) conditionMessage(e))
      showNotification(paste("Fit failed:", msg), type = "error", duration = 8)
      in_flight(NULL); start_next()
    }
  })

  # --- fits summary frame ---------------------------------------------
  fits_df <- reactive({
    fits <- session_fits(); req(length(fits) > 0)
    rows <- lapply(names(fits), function(id) {
      f <- fits[[id]]; s <- f$summary; r2 <- f$R2
      data.frame(
        fit_id       = id,
        channel      = fit_channel_of(f, id),
        curve        = f$rc_type %||% NA_character_,
        r2           = if (!is.null(r2)) r2$Estimate else NA_real_,
        r2_lo        = if (!is.null(r2)) r2$Q2.5 else NA_real_,
        r2_hi        = if (!is.null(r2)) r2$Q97.5 else NA_real_,
        weekly_spend = if (!is.null(s)) s$weekly_spend else NA_real_,
        kpi_current  = if (!is.null(s)) s$kpi_at_current else NA_real_,
        cost_per     = if (!is.null(s)) s$cp_at_current else NA_real_,
        peak_spend   = if (!is.null(s)) s$range_peak_spend else NA_real_,
        stringsAsFactors = FALSE
      )
    })
    do.call(rbind, rows)
  })

  # --- keep the fit selectors in sync ---------------------------------
  observeEvent(session_fits(), {
    fits <- session_fits()
    ids  <- names(fits)
    if (length(ids) == 0) {
      updateSelectInput(session, "view_fit_id", choices = character(0))
      updateSelectizeInput(session, "compare_fit_ids", choices = character(0))
      return()
    }
    choices <- setNames(ids, vapply(ids, function(id) fit_label_of(fits[[id]], id), character(1)))
    sel <- if (!is.null(input$view_fit_id) && input$view_fit_id %in% choices)
             input$view_fit_id else tail(unname(choices), 1)
    updateSelectInput(session, "view_fit_id", choices = choices, selected = sel)
    updateSelectizeInput(session, "compare_fit_ids", choices = choices,
                         selected = intersect(input$compare_fit_ids, unname(choices)))
  }, ignoreNULL = FALSE)

  # --- KPI value boxes / empty states ---------------------------------
  output$model_kpi_cards <- renderUI({
    if (is.null(app_data()))
      return(div(class = "text-center text-muted py-5",
        icon("database", class = "fa-2x mb-3"),
        tags$h5("No data loaded", class = "text-muted"),
        tags$p("Load data on the ", tags$b("Data"), " tab first, then fit models here.")))
    fits <- session_fits()
    if (length(fits) == 0)
      return(div(class = "text-center text-muted py-5",
        icon("wand-magic-sparkles", class = "fa-2x mb-3"),
        tags$h5("No models fitted yet", class = "text-muted"),
        tags$p("Pick a channel and curve type in the sidebar, then click ",
               tags$b("Fit channel"), " (or ", tags$b("Fit all channels"), ").")))
    df <- fits_df()
    vb <- function(title, value, ic, theme = "primary")
      value_box(title = title, value = value, showcase = icon(ic), theme = theme)
    layout_columns(
      fill = FALSE, col_widths = c(3, 3, 3, 3),
      vb("Models fitted", nrow(df), "wand-magic-sparkles"),
      vb("Channels",      dplyr::n_distinct(df$channel), "diagram-project"),
      vb("Avg Bayes R²", sprintf("%.2f", mean(df$r2, na.rm = TRUE)), "chart-line"),
      vb("Weak fits (R²<0.5)", sum(df$r2 < 0.5, na.rm = TRUE),
         "triangle-exclamation", theme = "warning")
    )
  })

  # --- fits summary reactable -----------------------------------------
  output$fits_table <- renderReactable({
    df <- fits_df()
    df$r2ci <- ifelse(is.na(df$r2_lo), "",
                      sprintf("[%.2f, %.2f]", df$r2_lo, df$r2_hi))
    reactable(
      df[, c("channel", "curve", "r2", "r2ci", "weekly_spend", "kpi_current", "cost_per", "peak_spend")],
      sortable = TRUE, striped = TRUE, highlight = TRUE, compact = TRUE,
      defaultColDef = colDef(align = "right"),
      defaultSorted = list(r2 = "desc"),
      columns = list(
        channel = colDef(name = "Channel", align = "left", minWidth = 120),
        curve   = colDef(name = "Curve", align = "left"),
        r2      = colDef(name = "Bayes R²", format = colFormat(digits = 3), maxWidth = 90),
        r2ci    = colDef(name = "95% CI", align = "left", maxWidth = 120),
        weekly_spend = colDef(name = "Weekly spend",
                              format = colFormat(prefix = "$", separators = TRUE, digits = 0)),
        kpi_current  = colDef(name = "KPI / wk",
                              format = colFormat(separators = TRUE, digits = 0)),
        cost_per     = colDef(name = "Cost / KPI",
                              format = colFormat(prefix = "$", separators = TRUE, digits = 2)),
        peak_spend   = colDef(name = "Peak-eff spend",
                              format = colFormat(prefix = "$", separators = TRUE, digits = 0))
      ),
      theme = roeh_reactable_theme(), defaultPageSize = 8
    )
  })

  # --- fit detail plots (read the selected fit directly) --------------
  selected_fit <- reactive({
    id <- input$view_fit_id
    validate(need(!is.null(id) && nzchar(id), "Fit a model, then pick it here."))
    f <- session_fits()[[id]]
    validate(need(!is.null(f), "That model is no longer available."))
    f
  })

  output$mplot_response <- renderPlot({ mrmopt::mrm_plot_response(selected_fit()) })
  output$mplot_return   <- renderPlot({ mrmopt::mrm_plot_return(selected_fit()) })
  output$mplot_costper  <- renderPlot({ mrmopt::mrm_plot_costper(selected_fit()) })
  output$mplot_diag     <- renderPlot({ mrmopt::mrm_plot_diagnostics(selected_fit()) })

  output$params_table <- renderReactable({
    p <- mrmopt::mrm_params(selected_fit())
    reactable(
      p[, c("name", "description", "center", "lower", "upper")],
      sortable = FALSE, compact = TRUE, striped = TRUE,
      columns = list(
        name        = colDef(name = "Parameter", minWidth = 100),
        description = colDef(name = "Description", minWidth = 260),
        center      = colDef(name = "Estimate", format = colFormat(separators = TRUE, digits = 2)),
        lower       = colDef(name = "Lower 95%", format = colFormat(separators = TRUE, digits = 2)),
        upper       = colDef(name = "Upper 95%", format = colFormat(separators = TRUE, digits = 2))
      ),
      theme = roeh_reactable_theme()
    )
  })

  # --- compare curves --------------------------------------------------
  output$mplot_compare <- renderPlot({
    ids <- input$compare_fit_ids
    validate(need(length(ids) >= 2, "Select at least two fitted models to compare."))
    fits <- session_fits()
    sel  <- fits[ids]
    names(sel) <- vapply(ids, function(id) fit_label_of(fits[[id]], id), character(1))
    mrmopt::mrms_plot_compare(sel, plot_type = input$compare_type %||% "response")
  })

  # --- fitted-models status (sidebar) ---------------------------------
  output$fit_status_cards <- renderUI({
    fits <- session_fits()
    if (length(fits) == 0)
      return(tags$small(class = "text-muted", "No models fitted yet."))
    tagList(lapply(names(fits), function(id) {
      f  <- fits[[id]]
      r2 <- if (!is.null(f$R2)) f$R2$Estimate else NA_real_
      ok <- !is.na(r2) && r2 >= 0.5
      card(class = "bg-light border-0 p-2 mb-1",
        div(class = "d-flex justify-content-between align-items-center",
          tags$small(tags$b(fit_channel_of(f, id)),
                     tags$span(class = "text-muted", paste0(" · ", f$rc_type %||% "?"))),
          tags$span(class = sprintf("badge %s", if (ok) "bg-success" else "bg-warning"),
                    if (is.na(r2)) "R² —" else sprintf("R² %.2f", r2))))
    }))
  })

  # Optimization status (Optimize tab, built later — inert for now)
  output$opt_status_card <- renderUI({
    ids <- opt_ids_log()
    if (length(ids) == 0)
      return(tags$small(class = "text-muted", "No optimizations run yet."))
    card(class = "bg-light border-0 p-1",
      tags$small(class = "font-monospace text-primary", icon("chart-bar"), " ", tail(ids, 1)))
  })

  # --- modeling assistant chat ----------------------------------------
  observeEvent(input$chat_user_input, {
    a <- agent()
    if (is.null(a)) {
      chat_append("chat", "Load data on the Data tab first, then I can help you fit and compare models.")
      return()
    }
    response <- a$stream_async(input$chat_user_input)
    chat_append("chat", response)
  })
}
