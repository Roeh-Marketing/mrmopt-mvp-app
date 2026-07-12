nav_panel(
  title = "Data",
  layout_sidebar(
    fillable = FALSE,

    # ------------------------------------------------------------------
    # Sidebar: upload + data status + channel filter
    # ------------------------------------------------------------------
    sidebar = sidebar(
      width = 320,
      open  = TRUE,

      tags$h6("Upload data", class = "text-muted mt-1 mb-1"),
      tags$p(
        class = "small text-muted mb-2",
        "A CSV/TSV with one row per channel-week and columns for ",
        tags$code("channel"), ", ", tags$code("week"), ", ",
        tags$code("spend"), ", ", tags$code("conversions"), "."
      ),

      fileInput(
        "data_upload",
        label       = NULL,
        accept      = c(".csv", ".tsv"),
        placeholder = "Upload spend/KPI CSV…",
        buttonLabel = icon("upload")
      ),

      actionButton(
        "load_sample_data",
        "Load sample data",
        icon  = icon("database"),
        class = "btn-sm btn-outline-secondary w-100 mb-2"
      ),

      uiOutput("data_status"),

      hr(class = "my-2"),

      tags$h6("Filter channels", class = "text-muted mb-2"),
      selectizeInput(
        "channel_filter",
        label    = NULL,
        choices  = NULL,
        multiple = TRUE,
        options  = list(
          placeholder = "All channels",
          plugins     = list("remove_button")
        )
      )
    ),

    # ------------------------------------------------------------------
    # Main: KPI cards -> table + chat -> per-channel plots
    # ------------------------------------------------------------------

    # 1. KPI value boxes (or empty state before any data is loaded)
    uiOutput("kpi_cards"),

    # 2. Summary table + data chat
    layout_columns(
      col_widths = c(7, 5),

      card(
        full_screen = TRUE,
        height      = "440px",
        card_header("Summary by channel"),
        reactableOutput("channel_table")
      ),

      card(
        full_screen = TRUE,
        height      = "440px",
        card_header(
          icon("robot"), " Ask about your data",
          class = "bg-primary text-white"
        ),
        chat_ui("data_chat", height = "100%", fill = TRUE)
      )
    ),

    # 3. Per-channel spend-vs-conversions plots (dynamic tabs + view toggle)
    card(
      full_screen = TRUE,
      height      = "520px",
      card_header(
        div(
          class = "d-flex justify-content-between align-items-center",
          span("Spend vs conversions by channel"),
          radioButtons(
            "plot_view",
            label    = NULL,
            choices  = c("Response" = "response", "Over time" = "time"),
            selected = "response",
            inline   = TRUE
          )
        )
      ),
      uiOutput("channel_plot_tabs")
    )
  )
)
