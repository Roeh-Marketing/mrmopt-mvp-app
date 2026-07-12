library(shiny)
library(readr)

# ---------------------------------------------------------------------------
# Top-level server: owns the shared uploaded data and delegates tab logic to
# per-panel modules (server_data.R, server_model.R). The Data tab is the entry
# point (upload lives in its sidebar); both modules read `app_data`.
# ---------------------------------------------------------------------------

app_server <- function(input, output, session) {

  # Shared source of truth: the uploaded (or sample) data frame.
  app_data <- reactiveVal(NULL)

  # Upload a CSV / TSV.
  observeEvent(input$data_upload, {
    req(input$data_upload)
    df <- tryCatch(
      readr::read_csv(input$data_upload$datapath, show_col_types = FALSE),
      error = function(e) NULL
    )
    if (is.null(df)) {
      showNotification("Could not read the uploaded file.", type = "error")
      return()
    }
    app_data(df)
  })

  # Load the built-in example dataset (5 channels, 104 weeks).
  observeEvent(input$load_sample_data, {
    app_data(mrmopt::mrmopt_data)
  })

  # Shared standardized frame (channel / week / spend / conversions) used by
  # every tab (standardize_data + inspect_data live in R/app_helpers.R).
  std_data <- reactive({
    req(app_data())
    std <- standardize_data(app_data())
    validate(need(!is.null(std),
                  "Could not detect channel / week / spend / conversions columns."))
    std
  })

  # Shared fit/optimization registry across the Model and Optimize tabs.
  reg <- new.env(parent = emptyenv()); reg$fits <- list(); reg$opts <- list()
  session_fits <- reactiveVal(list())
  session_opts <- reactiveVal(list())
  fit_ids_log  <- reactiveVal(character(0))
  opt_ids_log  <- reactiveVal(character(0))

  # Session-scoped writers, bound to THIS session's reactives. The manual Fit /
  # Run handlers call these directly (via `shared`), so they never depend on the
  # process-global store_fit/store_opt override being the current session's.
  store_fit_fn <- function(id, obj) {
    reg$fits[[id]] <- obj
    nf <- session_fits(); nf[[id]] <- obj; session_fits(nf)
    fit_ids_log(c(fit_ids_log(), id)); id
  }
  store_opt_fn <- function(id, obj) {
    reg$opts[[id]] <- obj
    no <- session_opts(); no[[id]] <- obj; session_opts(no)
    opt_ids_log(c(opt_ids_log(), id)); id
  }

  # On each (re)load, reset the registry and (re)install the GLOBAL store_fit/
  # store_opt overrides that the ellmer tools call — they delegate to the
  # session-scoped writers above. High priority so this runs before the modules.
  observeEvent(app_data(), {
    reg$fits <- list(); reg$opts <- list()
    session_fits(list()); session_opts(list())
    fit_ids_log(character(0)); opt_ids_log(character(0))
    store_fit <<- function(id, obj, registry = reg) store_fit_fn(id, obj)
    store_opt <<- function(id, obj, registry = reg) store_opt_fn(id, obj)
  }, priority = 100)

  shared <- list(
    reg = reg, fits = session_fits, opts = session_opts,
    fit_ids_log = fit_ids_log, opt_ids_log = opt_ids_log,
    store_fit = store_fit_fn, store_opt = store_opt_fn
  )

  # Per-tab server modules.
  server_welcome(input, output, session, app_data)
  server_data(input, output, session, app_data, std_data)
  server_model(input, output, session, app_data, std_data, shared)
  server_optimize(input, output, session, app_data, std_data, shared)
}
