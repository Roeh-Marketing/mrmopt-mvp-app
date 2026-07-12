nav_panel(
  title = "Optimize",
  layout_sidebar(
    fillable = FALSE,

    # ------------------------------------------------------------------
    # Sidebar: scenario controls
    # ------------------------------------------------------------------
    sidebar = sidebar(
      width = 340,
      open  = TRUE,

      tags$h6("Scenario", class = "text-muted mt-1 mb-1"),
      uiOutput("opt_prereq"),

      # Which fitted model to use per channel
      uiOutput("opt_channel_fits"),

      hr(class = "my-2"),

      # Budget + horizon
      checkboxInput("opt_use_current", "Use current spend as the budget", value = TRUE),
      numericInput("opt_budget", "Total budget", value = NA, min = 0),
      selectInput(
        "opt_nweeks", "Budget covers",
        choices  = c("1 week" = 1, "1 month (4 wks)" = 4,
                     "1 quarter (13 wks)" = 13, "1 year (52 wks)" = 52),
        selected = 1
      ),

      radioButtons(
        "opt_method", "Method",
        choices  = c("Point estimate" = "point", "Posterior (uncertainty)" = "posterior"),
        selected = "point"
      ),

      radioButtons(
        "opt_constraint_mode", "Spend constraints",
        choices = c("Auto" = "auto", "Custom" = "custom"),
        selected = "auto", inline = TRUE
      ),
      conditionalPanel(
        condition = "input.opt_constraint_mode == 'custom'",
        sliderInput("opt_pct", "Allow spend to move ± from current",
                    min = 5, max = 100, value = 30, step = 5, post = "%"),
        accordion(
          open = FALSE,
          accordion_panel(
            "Per-channel overrides", icon = icon("sliders"),
            uiOutput("opt_channel_constraints")
          )
        )
      ),

      div(
        class = "d-grid gap-2 mt-2",
        actionButton("run_scenario", "Run scenario",
                     icon = icon("play"), class = "btn-primary")
      )
    ),

    # ------------------------------------------------------------------
    # Main: KPI cards -> allocation table -> charts + scenario chat
    # ------------------------------------------------------------------
    uiOutput("opt_kpi_cards"),

    card(
      full_screen = TRUE,
      height      = "360px",
      card_header("Optimal allocation — current vs optimal"),
      reactableOutput("opt_alloc_table")
    ),

    layout_columns(
      col_widths = c(7, 5),

      card(
        full_screen = TRUE,
        height      = "520px",
        card_header("Scenario charts"),
        navset_tab(
          nav_panel("Allocation",  plotOutput("oplot_allocation", height = "440px")),
          nav_panel("Change",      plotOutput("oplot_comparison", height = "440px")),
          nav_panel("Curves",      plotOutput("oplot_curves",     height = "440px")),
          nav_panel("Returns",     plotOutput("oplot_returns",    height = "440px")),
          nav_panel("Uncertainty", plotOutput("oplot_posterior",  height = "440px"))
        )
      ),

      card(
        full_screen = TRUE,
        height      = "520px",
        card_header(
          icon("robot"), " Scenario planner",
          class = "bg-primary text-white"
        ),
        chat_ui("opt_chat", height = "100%", fill = TRUE)
      )
    )
  )
)
