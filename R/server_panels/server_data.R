library(shiny)
library(bslib)
library(shinychat)
library(dplyr)
library(tidyr)
library(reactable)
library(scales)
library(ggplot2)

# ---------------------------------------------------------------------------
# Data-tab server: KPI cards, by-channel reactable, btw data chat,
# per-channel spend-vs-conversions plots. `app_data` is the shared upload;
# `std_data` is the shared standardized frame (passed from app_server).
# Shared helpers (%||%, theme_roeh, standardize_data, roeh_reactable_theme,
# ROEH colors) live in R/app_helpers.R.
# ---------------------------------------------------------------------------
server_data <- function(input, output, session, app_data, std_data) {

  # --- chat plot serving ----------------------------------------------
  # The chat's markdown renderer strips `data:` URIs from images, so plots the
  # run-R tool draws are written to a served file and referenced by a real URL.
  plot_dir    <- file.path(tempdir(), paste0("datachat_", session$token))
  dir.create(plot_dir, showWarnings = FALSE, recursive = TRUE)
  plot_prefix <- paste0("datachat-plots-", substr(session$token, 1, 8))
  shiny::addResourcePath(plot_prefix, plot_dir)
  session$onSessionEnded(function() {
    try(shiny::removeResourcePath(plot_prefix), silent = TRUE)
    try(unlink(plot_dir, recursive = TRUE), silent = TRUE)
  })
  save_chat_plot <- function(data_uri) {
    b64 <- sub("^data:[^,]*,", "", data_uri)
    raw <- tryCatch(base64enc::base64decode(b64), error = function(e) NULL)
    if (is.null(raw)) return(NULL)
    fn <- paste0(format(Sys.time(), "%H%M%S"), "-", sample.int(1e6, 1), ".png")
    writeBin(raw, file.path(plot_dir, fn))
    paste0(plot_prefix, "/", fn)
  }

  # --- reactives -------------------------------------------------------
  data_meta <- reactive({ req(app_data()); inspect_data(app_data()) })

  observeEvent(std_data(), {
    chans <- sort(unique(std_data()$channel))
    updateSelectizeInput(session, "channel_filter",
                         choices = chans, selected = character(0))
  })

  filtered_data <- reactive({
    d <- std_data()
    sel <- input$channel_filter
    if (is.null(sel) || length(sel) == 0) d else dplyr::filter(d, channel %in% sel)
  })

  channel_summary <- reactive({
    d <- filtered_data(); req(nrow(d) > 0)
    d |>
      dplyr::group_by(channel) |>
      dplyr::summarise(
        weeks       = dplyr::n_distinct(week),
        total_spend = sum(spend, na.rm = TRUE),
        total_conv  = sum(conversions, na.rm = TRUE),
        .groups     = "drop"
      ) |>
      dplyr::mutate(
        avg_weekly_spend = total_spend / weeks,
        cpa              = total_spend / total_conv,
        pct_spend        = total_spend / sum(total_spend)
      ) |>
      dplyr::arrange(dplyr::desc(total_spend))
  })

  # --- data chat agent (btw run-R powered) -----------------------------
  data_agent <- reactiveVal(NULL)

  observeEvent(std_data(), {
    # expose the standardized frame to btw_tool_run_r (evaluates in globalenv)
    assign("mrmopt_chat_data", as.data.frame(std_data()), envir = globalenv())

    if (!nzchar(Sys.getenv("ANTHROPIC_API_KEY"))) {
      data_agent(NULL)
      return()
    }
    a <- tryCatch(make_data_agent(), error = function(e) {
      showNotification(paste("Could not start data chat:", e$message), type = "warning")
      NULL
    })
    data_agent(a)
    if (!is.null(a)) {
      tryCatch({
        response <- a$stream_async(paste(
          "Greet the user in one sentence, then use the run tool to report the number of",
          "channels, the date range, and total spend in mrmopt_chat_data. Invite a question."
        ))
        chat_append("data_chat", response)
      }, error = function(e) NULL)
    }
  })

  observeEvent(input$data_chat_user_input, {
    a <- data_agent()
    if (is.null(a)) {
      chat_append("data_chat",
        "Upload a dataset (or click **Load sample data**) first, then ask me about it.")
      return()
    }
    # Stream the text answer, then surface any plot the run-R tool drew (it lands
    # in a tool result as an inline image and isn't part of the streamed text).
    # Save each to a served file and reference it by URL — the chat's markdown
    # renderer strips `data:` URIs but keeps normal URLs.
    n0 <- length(a$get_turns())
    stream <- a$stream_async(input$data_chat_user_input)
    promises::then(
      chat_append("data_chat", stream),
      onFulfilled = function(value) {
        for (uri in extract_chat_images(a, from_turn = n0 + 1L)) {
          url <- save_chat_plot(uri)
          # Raw <img> with an inline max-width so it scales to the chat pane
          # (shinychat renders raw HTML via rehype-raw; inline style always wins).
          if (!is.null(url))
            chat_append(
              "data_chat",
              sprintf('<img src="%s" alt="plot" style="max-width:100%%;height:auto;border-radius:8px;">', url)
            )
        }
      }
    )
  })

  # --- KPI cards / empty state ----------------------------------------
  output$kpi_cards <- renderUI({
    if (is.null(app_data())) {
      return(
        div(class = "text-center text-muted py-5",
          icon("chart-line", class = "fa-2x mb-3"),
          tags$h5("No data loaded yet", class = "text-muted"),
          tags$p(class = "mb-0",
            "Upload a spend / KPI CSV, or click ", tags$b("Load sample data"),
            " in the sidebar to explore the built-in example.")
        )
      )
    }
    d <- filtered_data(); req(nrow(d) > 0)
    fmt_m  <- function(x) format(x, "%b %Y")
    dr     <- range(d$week, na.rm = TRUE)
    tot_sp <- sum(d$spend, na.rm = TRUE)
    tot_cv <- sum(d$conversions, na.rm = TRUE)
    vb <- function(title, value, ic, theme = "primary")
      value_box(title = title, value = value, showcase = icon(ic), theme = theme)
    layout_columns(
      fill = FALSE,
      col_widths = c(2, 3, 2, 2, 3),
      vb("Channels",     dplyr::n_distinct(d$channel),                    "diagram-project"),
      vb("Date range",   paste(fmt_m(dr[1]), "–", fmt_m(dr[2])),     "calendar"),
      vb("Total spend",  scales::dollar(tot_sp, accuracy = 1),            "sack-dollar"),
      vb("Conversions",  scales::comma(tot_cv),                           "bullseye"),
      vb("Spend / conv", scales::dollar(tot_sp / tot_cv, accuracy = 0.01), "tag", theme = "warning")
    )
  })

  # --- reactable summary (sortable, searchable, Total footer) ----------
  output$channel_table <- renderReactable({
    s <- channel_summary()
    tot_spend <- sum(s$total_spend); tot_conv <- sum(s$total_conv)
    reactable(
      s,
      sortable      = TRUE,
      searchable    = TRUE,
      striped       = TRUE,
      highlight     = TRUE,
      compact       = TRUE,
      defaultColDef = colDef(align = "right"),
      defaultSorted = list(total_spend = "desc"),
      columns = list(
        channel = colDef(name = "Channel", align = "left", minWidth = 130, footer = "Total"),
        weeks   = colDef(name = "Weeks", maxWidth = 80),
        total_spend = colDef(
          name = "Total spend",
          format = colFormat(prefix = "$", separators = TRUE, digits = 0),
          footer = scales::dollar(tot_spend, accuracy = 1)),
        total_conv = colDef(
          name = "Conversions",
          format = colFormat(separators = TRUE, digits = 0),
          footer = scales::comma(tot_conv)),
        avg_weekly_spend = colDef(
          name = "Avg weekly spend",
          format = colFormat(prefix = "$", separators = TRUE, digits = 0)),
        cpa = colDef(
          name = "Spend / conv",
          format = colFormat(prefix = "$", separators = TRUE, digits = 2),
          footer = scales::dollar(tot_spend / tot_conv, accuracy = 0.01)),
        pct_spend = colDef(
          name = "% of spend",
          format = colFormat(percent = TRUE, digits = 1),
          footer = "100%")
      ),
      theme = roeh_reactable_theme(),
      defaultPageSize = 10
    )
  })

  # --- per-channel plots (dynamic tabs + Response/Over-time toggle) ----
  output$channel_plot_tabs <- renderUI({
    if (is.null(app_data()))
      return(div(class = "text-muted text-center py-5", "Load data to see per-channel plots."))
    chans <- sort(unique(filtered_data()$channel))
    req(length(chans) > 0)
    panels <- lapply(seq_along(chans), function(i) {
      nav_panel(chans[i], plotOutput(paste0("chplot_", i), height = "380px"))
    })
    do.call(navset_tab, panels)
  })

  observe({
    req(app_data())
    chans <- sort(unique(filtered_data()$channel))
    for (i in seq_along(chans)) {
      local({
        ii <- i
        ch <- chans[ii]
        output[[paste0("chplot_", ii)]] <- renderPlot({
          view <- input$plot_view %||% "response"
          d <- dplyr::filter(std_data(), channel == ch)
          req(nrow(d) > 0)
          if (identical(view, "time")) {
            coef <- max(d$spend, na.rm = TRUE) / max(d$conversions, na.rm = TRUE)
            if (!is.finite(coef) || coef == 0) coef <- 1
            ggplot(d, aes(x = week)) +
              geom_line(aes(y = spend), color = "#15233F", linewidth = 0.8) +
              geom_line(aes(y = conversions * coef), color = "#E5B94E", linewidth = 0.8) +
              scale_y_continuous(
                name     = "Spend",
                labels   = scales::label_dollar(),
                sec.axis = sec_axis(~ . / coef, name = "Conversions",
                                    labels = scales::label_comma())) +
              labs(x = NULL, title = ch) +
              theme_roeh() +
              theme(axis.title.y.right = element_text(color = "#B8890F"))
          } else {
            ggplot(d, aes(x = spend, y = conversions)) +
              geom_point(color = "#15233F", alpha = 0.6, size = 2) +
              geom_smooth(method = "loess", formula = y ~ x, se = TRUE,
                          color = "#E5B94E", fill = "#E8D8B8") +
              scale_x_continuous(labels = scales::label_dollar()) +
              scale_y_continuous(labels = scales::label_comma()) +
              labs(x = "Weekly spend", y = "Conversions", title = ch) +
              theme_roeh()
          }
        })
      })
    }
  })

  # --- sidebar data status --------------------------------------------
  output$data_status <- renderUI({
    if (is.null(app_data()))
      return(tags$p(class = "small text-muted", "No data loaded."))
    d    <- std_data()
    meta <- data_meta()
    dr   <- range(d$week, na.rm = TRUE)
    tags$div(class = "small",
      tags$div(class = "text-success mb-1",
        icon("circle-check"),
        sprintf(" %s rows · %s channels",
                scales::comma(nrow(d)), dplyr::n_distinct(d$channel))),
      tags$div(class = "text-muted",
        icon("calendar"), " ",
        format(dr[1], "%b %d, %Y"), " – ", format(dr[2], "%b %d, %Y")),
      tags$div(class = "text-muted mt-1", "Columns: ",
        tags$code(meta$channel_col), " ", tags$code(meta$date_col), " ",
        tags$code(meta$spend_col), " ", tags$code(meta$kpi_col))
    )
  })
}
