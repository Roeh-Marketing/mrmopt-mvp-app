nav_panel(
  title = "Welcome",
  div(
    class = "mx-auto p-3",
    style = "max-width: 660px;",

    # ------------------------------------------------------------------
    # Hero
    # ------------------------------------------------------------------
    div(
      class = "text-center mb-4 mt-2",
      div(
        class = "d-inline-flex align-items-center justify-content-center mb-3",
        style = "width:60px;height:60px;border-radius:16px;background:var(--bs-primary);",
        icon("chart-line", style = "font-size:28px;color:var(--bs-warning);")
      ),
      tags$h1("mrmopt", class = "mb-0", style = "font-size:2rem;"),
      div(class = "text-muted mb-2", "Media Mix Planner"),
      tags$p(
        class = "text-secondary mx-auto", style = "max-width:480px;",
        "Plan your marketing budget with Bayesian media-mix modeling — upload spend and KPI ",
        "data, fit response curves, and find the allocation that maximizes conversions, guided ",
        "by an AI assistant."
      )
    ),

    # ------------------------------------------------------------------
    # Three-step overview
    # ------------------------------------------------------------------
    layout_columns(
      col_widths = c(4, 4, 4), gap = "0.75rem", class = "mb-4",
      card(class = "text-center border-0 bg-light", card_body(
        icon("database", class = "text-secondary mb-1", style = "font-size:20px;"),
        div(class = "fw-semibold small", "Data"),
        div(class = "text-muted small", "Upload and explore"))),
      card(class = "text-center border-0 bg-light", card_body(
        icon("chart-line", class = "text-secondary mb-1", style = "font-size:20px;"),
        div(class = "fw-semibold small", "Model"),
        div(class = "text-muted small", "Fit response curves"))),
      card(class = "text-center border-0 bg-light", card_body(
        icon("sliders", class = "text-secondary mb-1", style = "font-size:20px;"),
        div(class = "fw-semibold small", "Optimize"),
        div(class = "text-muted small", "Reallocate budget")))
    ),

    # ------------------------------------------------------------------
    # Bring-your-own-key config
    # ------------------------------------------------------------------
    card(
      class = "mb-3",
      card_header(icon("robot"), " Connect your AI assistant"),
      card_body(
        tags$p(
          class = "text-secondary small mb-3",
          "Bring your own key from a supported provider. It stays in your session and is never stored."
        ),
        radioButtons(
          "welcome_provider", "Provider",
          choices = c("Anthropic — Claude" = "anthropic",
                      "OpenAI — ChatGPT"   = "openai",
                      "Google — Gemini"    = "google"),
          selected = "anthropic", inline = TRUE
        ),
        uiOutput("welcome_provider_config"),
        actionButton("welcome_start", "Start planning",
                     icon = icon("arrow-right"), class = "btn-primary w-100 mt-2"),
        div(class = "text-center text-muted small mt-2",
            icon("lock"), " Your key never leaves your browser session.")
      )
    ),

    # ------------------------------------------------------------------
    # Demo · managed access · learn more
    # ------------------------------------------------------------------
    div(class = "text-center mb-3",
      actionLink("welcome_demo",
        tagList(icon("flask"), " Explore the demo with sample data — no key needed"))
    ),

    div(class = "d-flex align-items-center gap-2 my-3",
      tags$div(class = "flex-grow-1 border-top"),
      tags$span(class = "text-muted small", "or"),
      tags$div(class = "flex-grow-1 border-top")),

    div(class = "d-flex gap-2 justify-content-center align-items-center mb-4 flex-wrap",
      tags$span(class = "text-secondary small", "Prefer managed access?"),
      actionButton("welcome_login", "Log in", class = "btn-outline-secondary btn-sm"),
      actionButton("welcome_subscribe", tagList(icon("star"), " Subscribe"),
                   class = "btn-outline-secondary btn-sm")),

    tags$a(
      href = "https://bdshaff.github.io/mrmopt/", target = "_blank",
      class = "text-decoration-none",
      card(class = "border", card_body(
        div(class = "d-flex align-items-center gap-3",
          icon("book", class = "text-primary", style = "font-size:20px;"),
          div(class = "flex-grow-1",
            div(class = "fw-semibold", "Learn more about mrmopt"),
            div(class = "text-secondary small",
                "The R package powering the models and optimization")),
          tags$span(class = "text-primary small text-nowrap",
                    "Read the docs ", icon("arrow-right")))))
    )
  )
)
