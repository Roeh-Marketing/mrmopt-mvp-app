library(ellmer)
library(btw)

# ---------------------------------------------------------------------------
# Data-exploration chat agent
#
# A lightweight ellmer chat, separate from the modeling agent, scoped to
# descriptive questions about the uploaded dataset ("which channel grew spend
# most YoY?", "average weekly spend in 2024?"). It answers by *running* dplyr
# via btw's run-R tool — every number comes from executed code, never a guess.
#
# The data is made available to the tool by assigning it into the global
# environment under `data_name` (see server_data.R); btw_tool_run_r() evaluates
# there. NOTE: btw_tool_run_r executes arbitrary, unsandboxed R in the global
# env. This is acceptable for the local MVP; before any public deploy, swap to a
# scoped eval environment or drop the run tool.
# ---------------------------------------------------------------------------

#' Create the data-exploration chat agent.
#'
#' Reads the Anthropic API key from the ANTHROPIC_API_KEY env var automatically.
#'
#' @param model Claude model to use.
#' @param prompt_path Path to the data-chat system prompt.
make_data_agent <- function(
    model       = "claude-sonnet-4-6",
    prompt_path = file.path(getwd(), "prompts", "data_chat_prompt.md")
) {
  # Ensure btw's run-R tool is enabled for this process.
  options(btw.run_r.enabled = TRUE)

  system_prompt <- paste(readLines(prompt_path, warn = FALSE), collapse = "\n")

  chat <- chat_anthropic(
    system_prompt = system_prompt,
    model         = model
  )

  # Just the two tools this chat needs: describe the data frame + run R code.
  chat$register_tools(btw_tools("env_describe_data_frame", "run_r"))

  chat
}
