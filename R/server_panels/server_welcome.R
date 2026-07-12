library(shiny)
library(bslib)

# ---------------------------------------------------------------------------
# Welcome-tab server. Mostly a non-functional onboarding mockup: the provider
# picker swaps the key placeholder + model list, "Start planning" jumps to the
# Data tab, and the demo link loads the sample dataset. Wiring the entered key
# into the agents (BYOK) is future work — see NEED_IMPLEMENT.md / the build brief.
# `app_data` is the shared upload (so the demo link can seed it).
# ---------------------------------------------------------------------------
server_welcome <- function(input, output, session, app_data) {

  provider_models <- list(
    anthropic = c("Claude Sonnet 4.6" = "claude-sonnet-4-6",
                  "Claude Opus 4.8"   = "claude-opus-4-8",
                  "Claude Haiku 4.5"  = "claude-haiku-4-5"),
    openai    = c("GPT-4o" = "gpt-4o", "GPT-4.1" = "gpt-4.1", "o4-mini" = "o4-mini"),
    google    = c("Gemini 2.5 Pro" = "gemini-2.5-pro", "Gemini 2.5 Flash" = "gemini-2.5-flash")
  )
  key_hints <- list(anthropic = "sk-ant-…", openai = "sk-…", google = "AIza…")

  # Provider-specific key placeholder + model list
  output$welcome_provider_config <- renderUI({
    p <- input$welcome_provider %||% "anthropic"
    div(class = "row g-2 mb-1",
      div(class = "col-sm-7",
        passwordInput("welcome_key", "API key", placeholder = key_hints[[p]], width = "100%")),
      div(class = "col-sm-5",
        selectInput("welcome_model", "Model", choices = provider_models[[p]], width = "100%"))
    )
  })

  # Start planning -> jump to the Data tab (mockup: no real auth)
  observeEvent(input$welcome_start, {
    nav_select("main_nav", "Data", session = session)
  })

  # Demo -> load the built-in sample and open the Data tab
  observeEvent(input$welcome_demo, {
    app_data(mrmopt::mrmopt_data)
    showNotification("Loaded the sample dataset — explore the Data tab.", type = "message")
    nav_select("main_nav", "Data", session = session)
  })

  # Managed-access placeholders
  observeEvent(input$welcome_login, {
    showNotification("Managed accounts are coming soon. For now, add your own API key above.",
                     type = "message")
  })
  observeEvent(input$welcome_subscribe, {
    showNotification("Subscriptions are coming soon. For now, add your own API key above.",
                     type = "message")
  })
}
