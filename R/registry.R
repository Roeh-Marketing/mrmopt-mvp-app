# Session-level registry for fit and optimization objects.
# In Phase 3, server.R replaces .registry with reactiveValues() and wires
# reactive equivalents; tool wrappers accept an optional `registry` arg.

.registry <- new.env(parent = emptyenv())
.registry$fits <- list()
.registry$opts <- list()

new_fit_id <- function(channel) {
  slug <- gsub("[^a-z0-9]", "_", tolower(channel))
  paste0("fit_", slug, "_", format(Sys.time(), "%H%M%S"))
}

new_opt_id <- function() {
  paste0("opt_", format(Sys.time(), "%H%M%S"))
}

store_fit <- function(id, obj, registry = .registry) {
  registry$fits[[id]] <- obj
  id
}

store_opt <- function(id, obj, registry = .registry) {
  registry$opts[[id]] <- obj
  id
}

get_fit <- function(id, registry = .registry) {
  obj <- registry$fits[[id]]
  if (is.null(obj)) stop("fit_id not found: ", id)
  obj
}

get_opt <- function(id, registry = .registry) {
  obj <- registry$opts[[id]]
  if (is.null(obj)) stop("opt_id not found: ", id)
  obj
}

list_fits <- function(registry = .registry) names(registry$fits)
list_opts <- function(registry = .registry) names(registry$opts)

reset_registry <- function(registry = .registry) {
  registry$fits <- list()
  registry$opts <- list()
  invisible(NULL)
}
