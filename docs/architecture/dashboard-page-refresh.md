# Dashboard page live refresh

A Dashboard HTML page can read live data through its own agent's MCP server. The host makes the
MCP call with stored credentials. The page receives the result through the checked frame bridge. No
model turn and no long-lived token in the HTML are needed.

## Page source

`openbot.dashboard_page` `write` accepts an optional `refresh` object:

```json
{ "server": "suite-campaigns-manager", "tool": "smartlead_warmup_stats", "arguments": { "last": 30 } }
```

`server` is the name of an MCP server that is enabled for the page owner agent. `tool` is one tool
of that server. `arguments` is optional and has a 4,096 character JSON limit. `refresh: null` removes
the source. A partial write that omits `refresh` keeps the source. A source is valid only on an HTML
page. List and read results include the source for the owner agent.

The stored page has the source in `refresh`. The page list and read views expose only
`live: true`. They do not expose the server, tool, or arguments to viewers. A client asks for the
field with the `dashboard-page-live=1` query flag on the existing page list, read, and action
routes. Older clients do not send the flag and keep the exact page shape. Older hosts ignore the
flag and do not send `live`, so a new client does not enable refresh against an older host. The
protocol 10 capability lists have no free slot, so this opt-in query avoids a new capability name.

## Host refresh path

`DashboardPagesService.refresh(pageId)` finds the visible page and its stored source. It calls the
bound `DashboardPageRefreshRunner`. In the desktop host and joined server host, the runner is
`AgentService.refreshDashboardPageData`. It:

1. Finds the named MCP server in `enabledMcpServers(page.agentId)`.
2. Inspects the server with the stored MCP credentials and reads the tool annotations.
3. Refuses the call unless the tool has `readOnlyHint: true`.
4. Calls the tool without an owner session or a chat approval prompt.
5. Parses `structuredContent`, or the JSON in the first text content block.
6. Returns the data with a 512,000 character limit.

The host uses its existing MCP OAuth, key header, stdio, and network transport. The HTML page cannot
choose a server, tool, or arguments at runtime. It can only ask the host to run the source that the
owner agent saved on that page. A removed or disabled server, a missing tool, a tool without
`readOnlyHint`, a sign-in refusal, a tool error, or invalid data fails the refresh without changing
the page. `window.openbotPage.refresh()` rejects.

The `storage:refresh-dashboard-page` IPC endpoint and `POST /v1/dashboard/pages/refresh` route use
the same service. The Team API route requires `dashboard-pages-v1` and a host refresh runner. It
returns `{ "data": ... }` or an error. A hidden or missing page gives 404. A page without a source
gives 400. A failed MCP call gives 502.

## Frame bridge and Refresh button

OpenBot gives a live page its own Refresh button in the Dashboard page header on desktop and in the
web client, and in the phone page toolbar on mobile. The button sends the frame message
`openbot/notifications/refresh`. The frame bootstrap then dispatches the DOM event `openbot:refresh`
in the page. A page handles this event with the same function as its own Refresh button.

`window.openbotPage.refresh` exists only when the Dashboard page view has `live: true`. It sends the
checked JSON-RPC message `openbot/refresh` with no arguments. The app calls the host and replies with
`{ "data": ... }` or a refusal. The reply has the same sandbox and origin checks as the other frame
requests. Refresh does not require a click because the page calls it on open; a user click on the
OpenBot Refresh button or the page's Refresh button calls the same page function and the same host
method.

Desktop uses the inline document for a live page so `chatVisualDocument` can add the method only
when the host marks the page live. Web uses the same inline document. Mobile uses its WebView
bridge (`apps/mobile/src/features/chat/model/html-page-document.ts`), forwards the request to the
host, and injects the reply script. A static preview or a page without `live` has no `refresh`
method or OpenBot Refresh button. The saved HTML fallback remains visible in both cases.

`docs/architecture/servers.md` covers the Dashboard pages API and storage. `docs/architecture/agents.md`
covers the frame bridge and message checks.

## Campaigns manager update

The campaigns manager updates the two SmartLead warm-up pages with `openbot.dashboard_page` `write`.
Keep the existing page IDs, titles, owners, saved cohort data, and 360 px layout. Do not create a new
schedule or routine. The existing hourly Suite SmartLead prefetch fills the cached snapshot.

Templates and `live-refresh.js` must use the frame bridge instead of an HTTP fetch:

1. Remove `LIVE_CONFIG` URLs and tokens from both templates. Remove `--snapshot-url`,
   `--snapshot-token`, and `SMARTLEAD_WARMUP_SNAPSHOT_TOKEN` from the builder procedure. Do not put
   an MCP token in saved HTML.
2. In `live-refresh.js`, replace `fetchSnapshot(url, token)` with a function that checks
   `window.openbotPage && typeof window.openbotPage.refresh === "function"`, calls
   `window.openbotPage.refresh()`, and passes the result to `snapshotToPayload`.
3. Call that function on page open, from the existing Refresh button, and from
   `window.addEventListener("openbot:refresh", refreshFromHost)`. Use no timer or polling. On a
   rejection or missing method, keep the embedded fallback snapshot and show the error in the
   existing live status line.
4. Rebuild both pages with the same saved cohorts and latest fallback snapshot. Write each page
   with `refresh: { "server": "suite-campaigns-manager", "tool": "smartlead_warmup_stats" }`.
   Omit `arguments` or keep its JSON under 4,096 characters.
5. Preview both pages at desktop width and 360 px in dark and light appearance. Confirm that the
   saved fallback shows, the Refresh button updates KPIs/charts/tables from cached stats without a
   chat message, no token appears in HTML or status text, and cohort edits/discards still work.
   Check that a missing bridge or a failed refresh leaves the fallback page readable.

Use this bridge shape in `live-refresh.js`:

```js
function refreshFromHost() {
  var bridge = window.openbotPage;
  if (!bridge || typeof bridge.refresh !== "function") {
    return Promise.reject(new Error("Live refresh is not available."));
  }
  return bridge.refresh().then(function (raw) {
    return snapshotToPayload(raw);
  });
}
window.addEventListener("openbot:refresh", refreshFromHost);
```

The builder writes the same HTML except for the embedded fallback snapshot and saved cohorts. The
page write keeps the existing page ID and adds the `refresh` source once:

```json
{
  "action": "write",
  "pageId": "<existing page id>",
  "html": "<generated full HTML>",
  "refresh": { "server": "suite-campaigns-manager", "tool": "smartlead_warmup_stats" }
}
```

The page's host source calls the cached `smartlead_warmup_stats` tool. It does not call SmartLead
or the manual `smartlead_warmup_refresh` tool. The host refuses the binding if the tool is not
read-only. Saved cohorts are still sent to the campaigns manager as chat messages; the host refresh
does not change cohorts.

## Checks

- `scripts/team-api-routes-e2e.ts` checks the opt-in page shape, the old-client page shape, the
  refresh runner call, the Team API route, and the error answers.
- `scripts/agent-mcp-tools-e2e.ts` checks `readOnlyHint` collection and the read-only refresh runner.
- `scripts/mobile-dashboard-pages-e2e.ts` checks the mobile frame refresh request, event, and reply,
  and the absence of the method on a page without live data.
