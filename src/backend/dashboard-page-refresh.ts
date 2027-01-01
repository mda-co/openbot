import type { DashboardPageRefreshResult, DashboardPageRefreshSource, McpServerConfig } from "@openbot/contracts/ipc";
import { DASHBOARD_PAGE_LIMITS } from "@openbot/contracts/ipc";
import { copyJsonValue, type JsonValue } from "@openbot/contracts/json-value";
import { type DynamicRecord, isDynamicRecord, isString } from "@openbot/contracts/runtime-values";
import { sourceText } from "@openbot/i18n/source";
import { Effect } from "effect";
import type { McpGatewayFailed } from "./agent/mcp-gateway";
import type { McpProbeOutcome, McpToolCallResult } from "./mcp-probe";

export class DashboardPageRefreshUnavailable extends Error {
  constructor() {
    super(sourceText("error.backend.dashboardPageRefreshUnavailable"));
    this.name = "DashboardPageRefreshUnavailable";
  }
}

export class DashboardPageRefreshFailed extends Error {
  constructor() {
    super(sourceText("error.backend.dashboardPageRefreshFailed"));
    this.name = "DashboardPageRefreshFailed";
  }
}

function parsedText(text: string): { value: JsonValue } | null {
  try {
    return { value: copyJsonValue(JSON.parse(text)) };
  } catch {
    return null;
  }
}

export function dashboardPageRefreshData(result: McpToolCallResult): DashboardPageRefreshResult {
  if (result.isError === true) throw new DashboardPageRefreshFailed();
  let data: JsonValue | undefined;
  if (result.structuredContent !== undefined) {
    if (!isDynamicRecord(result.structuredContent)) throw new DashboardPageRefreshFailed();
    try {
      data = copyJsonValue(result.structuredContent);
    } catch {
      throw new DashboardPageRefreshFailed();
    }
  } else if (Array.isArray(result.content)) {
    for (const item of result.content) {
      if (!isDynamicRecord(item) || item.type !== "text" || !isString(item.text)) continue;
      const parsed = parsedText(item.text);
      if (parsed !== null) {
        data = parsed.value;
        break;
      }
    }
  }
  if (data === undefined) throw new DashboardPageRefreshFailed();
  if (JSON.stringify(data).length > DASHBOARD_PAGE_LIMITS.refreshData) throw new DashboardPageRefreshFailed();
  return { data };
}

export const runDashboardPageRefresh = Effect.fn("DashboardPageRefresh.run")(function* (
  inspect: (config: McpServerConfig) => Effect.Effect<McpProbeOutcome, McpGatewayFailed>,
  callTool: (
    config: McpServerConfig,
    tool: string,
    args: DynamicRecord,
  ) => Effect.Effect<{ result: McpToolCallResult } | { error: string }, McpGatewayFailed>,
  config: McpServerConfig,
  source: DashboardPageRefreshSource,
) {
  const outcome = yield* inspect(config).pipe(Effect.mapError(() => new DashboardPageRefreshFailed()));
  if (outcome.error !== null) return yield* Effect.fail(new DashboardPageRefreshFailed());
  if (!outcome.readOnlyTools?.includes(source.tool)) return yield* Effect.fail(new DashboardPageRefreshUnavailable());
  const called = yield* callTool(config, source.tool, source.arguments ?? {}).pipe(
    Effect.mapError(() => new DashboardPageRefreshFailed()),
  );
  if ("error" in called) return yield* Effect.fail(new DashboardPageRefreshFailed());
  return yield* Effect.try({
    try: () => dashboardPageRefreshData(called.result),
    catch: () => new DashboardPageRefreshFailed(),
  });
});
