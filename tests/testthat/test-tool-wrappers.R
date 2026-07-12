library(testthat)
library(mrmopt)

# Source project files relative to project root
proj <- here::here()
source(file.path(proj, "R/registry.R"))
source(file.path(proj, "R/tool_wrappers.R"))

data(mrmopt_data)

# Use a fresh registry for each test so fits don't bleed across tests
fresh_reg <- function() {
  r <- new.env(parent = emptyenv())
  r$fits <- list()
  r$opts <- list()
  r
}

# ---------------------------------------------------------------------------
# inspect_data
# ---------------------------------------------------------------------------
test_that("inspect_data succeeds on mrmopt_data", {
  result <- inspect_data(mrmopt_data)
  expect_true(result$ok)
  expect_setequal(result$channels, c("Paid Search", "Paid Social", "Display", "Online Video", "TV"))
  expect_equal(result$spend_col, "spend")
  expect_equal(result$kpi_col, "conversions")
  expect_equal(result$n_rows, 520L)
})

test_that("inspect_data returns error on non-data-frame", {
  result <- inspect_data("not a df")
  expect_false(result$ok)
})

test_that("inspect_data warns about missing columns", {
  bad <- data.frame(x = 1:10, y = 1:10)
  result <- inspect_data(bad)
  expect_false(result$ok)
})

# ---------------------------------------------------------------------------
# fit_response (fast: 1 channel, gompertz, few iterations via Stan warmup override)
# We test with mrmopt_data for Paid Search — fast because data is small.
# ---------------------------------------------------------------------------
test_that("fit_response_tool stores fit and returns fit_id", {
  reg <- fresh_reg()
  result <- fit_response_tool(
    channel    = "Paid Search",
    data       = mrmopt_data,
    spend_col  = "spend",
    kpi_col    = "conversions",
    date_col   = "week",
    type       = "gompertz",
    registry   = reg
  )
  expect_true(result$ok)
  expect_match(result$fit_id, "^fit_paid_search_")
  expect_length(list_fits(reg), 1L)
})

test_that("fit_response_tool rejects unknown channel", {
  result <- fit_response_tool("Nonexistent", mrmopt_data)
  expect_false(result$ok)
  expect_match(result$error, "not found")
})

test_that("fit_response_tool rejects invalid curve type", {
  result <- fit_response_tool("Paid Search", mrmopt_data, type = "banana")
  expect_false(result$ok)
  expect_match(result$error, "Invalid curve type")
})

# ---------------------------------------------------------------------------
# summarize_fit, plot_fit, plot_diagnostics — require a real fit
# We reuse the fit from the test above via a module-level shared fit
# ---------------------------------------------------------------------------
local({
  reg <- fresh_reg()
  fit_result <- fit_response_tool(
    channel  = "Paid Search",
    data     = mrmopt_data,
    type     = "gompertz",
    registry = reg
  )

  test_that("summarize_fit returns params and summary", {
    skip_if(!fit_result$ok, "Skipping: fit failed")
    result <- summarize_fit(fit_result$fit_id, registry = reg)
    expect_true(result$ok)
    expect_true(!is.null(result$params))
  })

  test_that("summarize_fit errors on unknown fit_id", {
    result <- summarize_fit("fit_does_not_exist", registry = reg)
    expect_false(result$ok)
  })

  test_that("plot_fit returns a ggplot", {
    skip_if(!fit_result$ok, "Skipping: fit failed")
    result <- plot_fit(fit_result$fit_id, registry = reg)
    expect_true(result$ok)
    expect_s3_class(result$plot, "gg")
  })

  test_that("plot_diagnostics returns a plot", {
    skip_if(!fit_result$ok, "Skipping: fit failed")
    result <- plot_diagnostics(fit_result$fit_id, registry = reg)
    expect_true(result$ok)
  })
})

# ---------------------------------------------------------------------------
# Registry helpers
# ---------------------------------------------------------------------------
test_that("registry stores and retrieves fits", {
  reg <- fresh_reg()
  dummy <- list(x = 1)
  id <- store_fit("fit_test_001", dummy, reg)
  expect_equal(id, "fit_test_001")
  expect_identical(get_fit("fit_test_001", reg), dummy)
})

test_that("get_fit errors on missing id", {
  reg <- fresh_reg()
  expect_error(get_fit("nonexistent", reg))
})

test_that("reset_registry clears all state", {
  reg <- fresh_reg()
  store_fit("f1", list(), reg)
  store_opt("o1", list(), reg)
  reset_registry(reg)
  expect_length(list_fits(reg), 0L)
  expect_length(list_opts(reg), 0L)
})
