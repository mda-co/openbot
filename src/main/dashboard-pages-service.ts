import {
  type DashboardPage,
  type DashboardPageAction,
  type DashboardPageChange,
  type DashboardPageList,
  type DashboardPageRefreshResult,
  type DashboardPageRefreshSource,
  type DashboardPagesSnapshot,
  type DashboardPageView,
  dashboardPageSummary,
  dashboardPageView,
  isDashboardPageStoreAction,
} from "@openbot/contracts/ipc";
import { sourceText } from "@openbot/i18n/source";
import { Effect } from "effect";
import type { AgentDashboardPages, DashboardPageRoutine } from "../backend/agent/dashboard-page-tools";
import { type DashboardPageRefreshFailed, DashboardPageRefreshUnavailable } from "../backend/dashboard-page-refresh";
import {
  DashboardPageChangeRefused,
  type DashboardPagesStore,
  dashboardPageForSharing,
} from "../backend/dashboard-pages-store";
import { type StoredStateFailure, storedSync, toStoredStateFailure } from "../backend/stored-state-effects";
import { type DashboardPagePublisher, DashboardPagePublishFailure } from "./dashboard-page-publisher";

export type DashboardPageRoutines = (agentId: string) => readonly DashboardPageRoutine[];

export type DashboardPagePublishing = Pick<DashboardPagePublisher, "canPublish" | "publish" | "unpublish" | "remove">;

export interface DashboardPageListOptions {
  keep?: (agentId: string) => boolean;
  canPublish?: boolean;
  live?: boolean;
}

export interface DashboardPageRefreshRunner {
  refresh(
    page: DashboardPage,
    source: DashboardPageRefreshSource,
  ): Effect.Effect<DashboardPageRefreshResult, DashboardPageRefreshUnavailable | DashboardPageRefreshFailed>;
}

export class DashboardPagesService {
  readonly #store: Pick<DashboardPagesStore, "getSnapshot" | "mutate" | "removeAgent">;
  #routines: DashboardPageRoutines = () => [];
  #publishing: DashboardPagePublishing | null = null;
  #refresh: DashboardPageRefreshRunner | null = null;

  constructor(store: Pick<DashboardPagesStore, "getSnapshot" | "mutate" | "removeAgent">) {
    this.#store = store;
  }

  bindRoutines(routines: DashboardPageRoutines): void {
    this.#routines = routines;
  }

  bindPublishing(publishing: DashboardPagePublishing): void {
    this.#publishing = publishing;
  }

  bindRefresh(refresh: DashboardPageRefreshRunner): void {
    this.#refresh = refresh;
  }

  canPublish(): boolean {
    return this.#publishing?.canPublish() ?? false;
  }

  canRefresh(): boolean {
    return this.#refresh !== null;
  }

  list(options: DashboardPageListOptions = {}): DashboardPageList {
    return this.#list(this.#store.getSnapshot(), options);
  }

  read(pageId: string, options: DashboardPageListOptions = {}): DashboardPageView | null {
    const page = this.#store.getSnapshot().pages.find((candidate) => candidate.id === pageId);
    if (!page || (options.keep && !options.keep(page.agentId))) return null;
    return dashboardPageView(dashboardPageForSharing(page), this.#nextRefreshAt(page), options.live !== false);
  }

  readonly refresh = Effect.fn("DashboardPages.refresh")(function* (
    this: DashboardPagesService,
    pageId: string,
    options: Pick<DashboardPageListOptions, "keep"> = {},
  ) {
    const page = this.#store.getSnapshot().pages.find((candidate) => candidate.id === pageId);
    if (!page || (options.keep && !options.keep(page.agentId)))
      return yield* storedSync(() => {
        throw new DashboardPageChangeRefused("unknown-page");
      });
    const runner = this.#refresh;
    const source = page.refresh;
    if (!runner || !source)
      return yield* storedSync(() => {
        throw new DashboardPageRefreshUnavailable();
      });
    return yield* runner.refresh(page, source).pipe(
      Effect.catch((error) =>
        storedSync(() => {
          throw error;
        }),
      ),
    );
  }).bind(this);

  readonly change = Effect.fn("DashboardPages.change")(function* (
    this: DashboardPagesService,
    action: DashboardPageAction,
    authorize?: (page: DashboardPage) => void,
    options: DashboardPageListOptions = {},
  ) {
    if (authorize) {
      const page = this.#store.getSnapshot().pages.find((candidate) => candidate.id === action.pageId);
      yield* storedSync(() => {
        if (!page || (options.keep && !options.keep(page.agentId)))
          throw new DashboardPageChangeRefused("unknown-page");
        authorize(page);
      });
    }
    if (isDashboardPageStoreAction(action)) return this.#list(yield* this.#mutate(action), options);
    const publishing = this.#publishing;
    if (!publishing || (action.type === "publish" && !publishing.canPublish()))
      return yield* storedSync(() => {
        throw new DashboardPagePublishUnavailable();
      });
    yield* action.type === "publish"
      ? publishing.publish(action.pageId, action.password, action.expectedUpdatedAt, action.expectedPublishedAt)
      : publishing.unpublish(action.pageId);
    return this.#list(this.#store.getSnapshot(), options);
  }).bind(this);

  removeAgent(agentId: string): Effect.Effect<DashboardPageList, StoredStateFailure> {
    return this.#store.removeAgent(agentId).pipe(Effect.map((snapshot) => this.#list(snapshot, {})));
  }

  #mutate(change: DashboardPageChange) {
    if (change.type === "remove" && this.#publishing)
      return this.#publishing.remove(change.pageId).pipe(toStoredStateFailure);
    return this.#store.mutate(change);
  }

  forAgents(): AgentDashboardPages {
    const store = this.#store;
    const unavailable = () =>
      Effect.fail(new DashboardPagePublishFailure({ cause: new DashboardPagePublishUnavailable() }));
    return {
      getSnapshot: () => store.getSnapshot(),
      mutate: (change) => this.#mutate(change),
      removeAgent: (agentId) => store.removeAgent(agentId),
      canPublish: () => this.canPublish(),
      publish: (pageId, password, expectedUpdatedAt, expectedPublishedAt) =>
        this.#publishing?.publish(pageId, password, expectedUpdatedAt, expectedPublishedAt) ?? unavailable(),
      unpublish: (pageId) => this.#publishing?.unpublish(pageId) ?? unavailable(),
    };
  }

  #list(snapshot: DashboardPagesSnapshot, { keep, canPublish, live }: DashboardPageListOptions): DashboardPageList {
    const shown = snapshot.pages.filter((page) => !keep || keep(page.agentId));
    const pages = shown.map((page) =>
      dashboardPageSummary(dashboardPageForSharing(page, false), this.#nextRefreshAt(page), live !== false),
    );
    const main = shown.some((page) => page.id === snapshot.mainPageId) ? snapshot.mainPageId : undefined;
    const list: DashboardPageList = { revision: snapshot.revision, pages };
    if (main !== undefined) list.mainPageId = main;
    if (canPublish ?? this.canPublish()) list.canPublish = true;
    return list;
  }

  #nextRefreshAt(page: DashboardPage): string | undefined {
    if (page.routineId === undefined) return undefined;
    try {
      const routine = this.#routines(page.agentId).find((candidate) => candidate.id === page.routineId);
      return routine?.active ? routine.trigger.nextRunAt : undefined;
    } catch {
      return undefined;
    }
  }
}

export class DashboardPagePublishUnavailable extends Error {
  constructor() {
    super(sourceText("error.backend.dashboardPagePublishUnavailable"));
    this.name = "DashboardPagePublishUnavailable";
  }
}
