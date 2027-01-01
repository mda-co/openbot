import {
  canAdministerServer,
  type DashboardPage,
  parseDashboardPageAction,
  parseDashboardPageRead,
} from "@openbot/contracts/ipc";
import {
  DASHBOARD_PAGE_LIVE_QUERY,
  DASHBOARD_PAGES_CAPABILITY,
  DASHBOARD_PAGES_ROUTES,
} from "@openbot/contracts/team-protocol/dashboard-pages-v1";
import { sourceText } from "@openbot/i18n/source";
import { DashboardPageRefreshFailed, DashboardPageRefreshUnavailable } from "../../backend/dashboard-page-refresh";
import { DashboardPageChangeRefused } from "../../backend/dashboard-pages-store";
import { runCauseEffect } from "../../backend/effect-boundary";
import { DashboardPagePublishUnavailable } from "../dashboard-pages-service";
import type { TeamApiDashboardPages } from "./dependencies";
import { HttpError } from "./http-error";
import type { RouteOutcome, TeamApiRequestContext } from "./request-context";
import { readJson, requireAdmin, requireAgentLevel } from "./request-helpers";
import { dashboardAgentShown } from "./route-dashboard";

export async function routeDashboardPages(
  context: TeamApiRequestContext,
  pages: TeamApiDashboardPages | undefined,
  hiddenAgentIds: ReadonlySet<string>,
  agentIds: () => ReadonlySet<string>,
): Promise<RouteOutcome> {
  const { method, url, capabilities, member, request, json } = context;
  if (method !== "POST" || !Object.values(DASHBOARD_PAGES_ROUTES).some((path) => path === url.pathname))
    return "unmatched";
  const refresh = url.pathname === DASHBOARD_PAGES_ROUTES.refresh;
  if (!pages || !capabilities.has(DASHBOARD_PAGES_CAPABILITY) || (refresh && !pages.canRefresh()))
    throw new HttpError(400, sourceText("error.team.dashboardPagesUnsupported"));
  const body = await readJson(request);
  const shown = dashboardAgentShown(member.role, hiddenAgentIds, agentIds);
  const options = {
    keep: shown,
    canPublish: canAdministerServer(member.role) && pages.canPublish(),
    live: url.searchParams.get(DASHBOARD_PAGE_LIVE_QUERY) === "1",
  };
  if (url.pathname === DASHBOARD_PAGES_ROUTES.list) return json(200, pages.list(options));
  if (url.pathname === DASHBOARD_PAGES_ROUTES.read)
    return json(200, { page: pages.read(parseDashboardPageRead(body).pageId, options) });
  if (refresh) {
    const { pageId } = parseDashboardPageRead(body);
    try {
      return json(200, await runCauseEffect(pages.refresh(pageId, { keep: shown })));
    } catch (error) {
      if (error instanceof DashboardPageChangeRefused && error.reason === "unknown-page")
        throw new HttpError(404, error.message);
      if (error instanceof DashboardPageRefreshUnavailable) throw new HttpError(400, error.message);
      if (error instanceof DashboardPageRefreshFailed) throw new HttpError(502, error.message);
      throw error;
    }
  }
  const action = parseDashboardPageAction(body);
  const authorize = (page: DashboardPage) => {
    if (action.type === "publish") requireAdmin(member);
    requireAgentLevel(context, page.agentId, "chat");
  };
  try {
    return json(200, await runCauseEffect(pages.change(action, authorize, options)));
  } catch (error) {
    if (error instanceof DashboardPageChangeRefused)
      throw new HttpError(
        error.reason === "unknown-page" ? 404 : error.reason === "changed" ? 409 : 400,
        error.message,
      );
    if (error instanceof DashboardPagePublishUnavailable) throw new HttpError(409, error.message);
    throw error;
  }
}
