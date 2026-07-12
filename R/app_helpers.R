# ---------------------------------------------------------------------------
# Shared helpers used across tab modules (Data, Model, Optimize).
# Sourced early (alphabetically first under R/, and explicitly in app.R).
# ---------------------------------------------------------------------------

`%||%` <- function(a, b) if (is.null(a)) b else a

# Ro-eh brand palette (mirrors _brand.yml)
ROEH <- list(
  midnight = "#15233F", slate = "#3A4A6B", gold = "#E5B94E", gold_dk = "#B8890F",
  cream    = "#FBF6EC", stone = "#E8D8B8", sand = "#C9A86A", ink = "#2C2C2A"
)

# ---------------------------------------------------------------------------
# Brand-aligned ggplot theme (midnight / gold / stone)
# ---------------------------------------------------------------------------
theme_roeh <- function(base_size = 13) {
  ggplot2::theme_minimal(base_size = base_size) +
    ggplot2::theme(
      plot.background  = ggplot2::element_rect(fill = "transparent", color = NA),
      panel.background = ggplot2::element_rect(fill = "transparent", color = NA),
      panel.grid.minor = ggplot2::element_blank(),
      panel.grid.major = ggplot2::element_line(color = ROEH$stone, linewidth = 0.3),
      plot.title       = ggplot2::element_text(color = ROEH$midnight, face = "bold"),
      axis.title       = ggplot2::element_text(color = ROEH$slate)
    )
}

# ---------------------------------------------------------------------------
# Brand-aligned reactable theme (midnight header, cream stripes, stone borders)
# ---------------------------------------------------------------------------
roeh_reactable_theme <- function() {
  reactable::reactableTheme(
    headerStyle    = list(background = ROEH$midnight, color = "#FFFFFF"),
    footerStyle    = list(fontWeight = 600, borderTop = paste0("2px solid ", ROEH$midnight)),
    stripedColor   = ROEH$cream,
    highlightColor = ROEH$stone,
    borderColor    = ROEH$stone,
    cellPadding    = "6px 8px"
  )
}

# ---------------------------------------------------------------------------
# Standardize an uploaded frame to channel / week / spend / conversions,
# reusing inspect_data()'s column-role detection (from tool_wrappers.R).
# Returns NULL when the required roles can't be detected.
# ---------------------------------------------------------------------------
standardize_data <- function(df) {
  meta <- inspect_data(df)
  if (isTRUE(meta$ok) == FALSE) return(NULL)
  need <- list(meta$channel_col, meta$date_col, meta$spend_col, meta$kpi_col)
  if (any(vapply(need, is.null, logical(1)))) return(NULL)
  tibble::tibble(
    channel     = as.character(df[[meta$channel_col]]),
    week        = as.Date(df[[meta$date_col]]),
    spend       = suppressWarnings(as.numeric(df[[meta$spend_col]])),
    conversions = suppressWarnings(as.numeric(df[[meta$kpi_col]]))
  )
}

# ---------------------------------------------------------------------------
# Pull inline plot images out of an ellmer chat's turns (e.g. plots produced by
# btw_tool_run_r, which land in a ContentToolResult's value as ContentImageInline
# and are otherwise invisible in the streamed text). Returns data-URI strings for
# every image found in turns from `from_turn` onward. See how these are surfaced
# in R/server_panels/server_data.R (appended to the chat via chat_append).
# ---------------------------------------------------------------------------
extract_chat_images <- function(chat, from_turn = 1L) {
  turns <- tryCatch(chat$get_turns(), error = function(e) list())
  uris  <- character(0)
  if (length(turns) < from_turn) return(uris)
  for (ti in seq.int(from_turn, length(turns))) {
    contents <- tryCatch(turns[[ti]]@contents, error = function(e) NULL)
    for (co in contents) {
      if (inherits(co, "ellmer::ContentToolResult")) {
        val <- tryCatch(co@value, error = function(e) NULL)
        if (is.list(val)) for (v in val) {
          if (inherits(v, "ellmer::ContentImageInline"))
            uris <- c(uris, paste0("data:", v@type, ";base64,", v@data))
        }
      }
    }
  }
  uris
}
