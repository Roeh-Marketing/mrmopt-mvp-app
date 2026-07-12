library(shiny)
library(bslib)
library(shinychat)
library(mrmopt)
library(ellmer)
library(btw)
library(mirai)
library(purrr)
library(dplyr)
library(tidyr)
library(readr)
library(ggplot2)
library(scales)
library(reactable)

# Enable btw's run-R tool, used by the Data-tab chat (R/data_chat.R) to compute
# dplyr answers. NOTE: it executes model-written R in the global environment with
# no sandbox — acceptable for local/MVP use, but scope it to a restricted
# environment or disable it before any public deployment. See CAUTION.md.
options(btw.run_r.enabled = TRUE)

# Background worker pool for async Bayesian fitting (Model tab). Each fit is a
# ~1-min brms/Stan run; running it in a mirai daemon keeps the UI responsive.
# Preload mrmopt in the workers so only the first fit of each curve type pays
# the Stan compile cost.
mirai::daemons(2)
mirai::everywhere({ library(mrmopt) })
onStop(function() mirai::daemons(0))   # tear the pool down when the app exits

source("R/app_helpers.R")
source("R/registry.R")
source("R/tool_wrappers.R")
source("R/ellmer_tools.R")
source("R/data_chat.R")
source("R/opt_chat.R")
source("R/ui.R")
source("R/server_panels/server_welcome.R")
source("R/server_panels/server_data.R")
source("R/server_panels/server_model.R")
source("R/server_panels/server_optimize.R")
source("R/server.R")

shinyApp(app_ui, app_server)
