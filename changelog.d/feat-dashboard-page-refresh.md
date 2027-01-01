### Added

- Dashboard HTML pages can bind an optional read-only MCP refresh source (`refresh: { server, tool, arguments? }`) with `openbot.dashboard_page`. On page open and Refresh, OpenBot's native Refresh button (or the page's own button) calls `window.openbotPage.refresh()` and loads live data through the host's stored MCP credentials without a model turn or a token in the page. Older hosts and pages keep using the saved HTML fallback.
