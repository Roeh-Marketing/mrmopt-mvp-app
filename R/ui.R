library(shiny)
library(bslib)
library(shinychat)
library(reactable)

app_ui <- page_navbar(
  id = "main_nav",
  theme = bs_theme(version = 5, brand = TRUE),
  title = "mrmopt — Media Mix Planner",
  source("R/ui_panels/panel_welcome.R", local = TRUE)$value,
  source("R/ui_panels/panel_data.R", local = TRUE)$value,
  source("R/ui_panels/panel_model.R", local = TRUE)$value,
  nav_panel(title = "Forecast", p("forecast tab")),
  source("R/ui_panels/panel_optimize.R", local = TRUE)$value,
  nav_panel(title = "Report", p("reporting handling tab")),
  nav_spacer()
  
)
