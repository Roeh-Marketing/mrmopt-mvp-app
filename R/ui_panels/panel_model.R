nav_panel(
  title = "Model",
  layout_sidebar(
    fillable = FALSE,

    # ------------------------------------------------------------------
    # Sidebar: fit controls + fitted-models status
    # ------------------------------------------------------------------
    sidebar = sidebar(
      width = 320,
      open  = TRUE,

      tags$h6("Fit a response curve", class = "text-muted mt-1 mb-1"),
      tags$p(
        class = "small text-muted mb-2",
        "Fit a Bayesian saturation curve for a channel. Fitting runs in the ",
        "background (~1 min per channel) — the app stays usable while it runs."
      ),

      selectizeInput(
        "fit_channel_sel", "Channel",
        choices = NULL,
        options = list(placeholder = "Select a channel")
      ),

      selectInput(
        "fit_curve_type", "Curve type",
        choices = c(
          "Gompertz"           = "gompertz",
          "Logistic"           = "logistic",
          "Log-logistic"       = "log_logistic",
          "Reflected Gompertz" = "reflected_gompertz",
          "Weibull"            = "weibull",
          "Reflected Weibull"  = "reflected_weibull"
        ),
        selected = "gompertz"
      ),

      accordion(
        open = FALSE,
        accordion_panel(
          "Advanced priors", icon = icon("sliders"),
          sliderInput("prior_midpoint", "Midpoint range (fraction of spend)",
                      min = 0, max = 1, value = c(0.1, 0.9), step = 0.05),
          numericInput("prior_ceiling", "Ceiling max (× observed max KPI)",
                       value = 5, min = 1, step = 0.5),
          numericInput("prior_floor", "Floor min (KPI units)", value = 0, min = 0)
        )
      ),

      div(
        class = "d-grid gap-2 mt-2",
        input_task_button("fit_channel", "Fit channel",
                          icon = icon("wand-magic-sparkles")),
        input_task_button("fit_all", "Fit all channels",
                          icon = icon("layer-group"))
      ),

      hr(class = "my-2"),
      tags$h6("Fitted models", class = "text-muted mb-2"),
      uiOutput("fit_status_cards")
    ),

    # ------------------------------------------------------------------
    # Main: KPI cards -> fits table + chat -> fit detail
    # ------------------------------------------------------------------

    # 1. Model KPI value boxes (or empty state)
    uiOutput("model_kpi_cards"),

    # 2. Fits summary + modeling chat
    layout_columns(
      col_widths = c(7, 5),

      card(
        full_screen = TRUE,
        height      = "360px",
        card_header("Fit summary"),
        reactableOutput("fits_table")
      ),

      card(
        full_screen = TRUE,
        height      = "360px",
        card_header(
          icon("robot"), " Modeling assistant",
          class = "bg-primary text-white"
        ),
        chat_ui("chat", height = "100%", fill = TRUE)
      )
    ),

    # 3. Fit detail — selector keyed on fit_id, feeding fixed sub-tabs
    card(
      full_screen = TRUE,
      height      = "560px",
      card_header(
        div(
          class = "d-flex justify-content-between align-items-center flex-wrap gap-2",
          span("Fit detail"),
          div(
            class = "d-flex align-items-center gap-2",
            tags$small(class = "text-muted", "Model"),
            div(style = "min-width:260px;",
                selectInput("view_fit_id", label = NULL, choices = NULL, width = "260px"))
          )
        )
      ),
      navset_tab(
        nav_panel("Response",    plotOutput("mplot_response", height = "420px")),
        nav_panel("Returns",     plotOutput("mplot_return",   height = "420px")),
        nav_panel("Cost per",    plotOutput("mplot_costper",  height = "420px")),
        nav_panel("Diagnostics", plotOutput("mplot_diag",     height = "420px")),
        nav_panel("Parameters",  reactableOutput("params_table")),
        nav_panel(
          "Compare",
          div(
            class = "d-flex align-items-end gap-3 flex-wrap mb-2",
            div(style = "min-width:320px; flex:1;",
              selectizeInput("compare_fit_ids", "Models to compare (pick 2+)",
                choices = NULL, multiple = TRUE, width = "100%",
                options = list(placeholder = "Select two or more fits",
                               plugins = list("remove_button")))),
            radioButtons("compare_type", label = NULL, inline = TRUE,
              choices = c("Response" = "response", "Returns" = "return",
                          "Cost per" = "costper"),
              selected = "response")
          ),
          plotOutput("mplot_compare", height = "360px")
        )
      )
    )
  )
)
