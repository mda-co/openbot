import type { JsonValue } from "@openbot/contracts/json-value";
import type { ComponentType } from "react";
import { TurboModuleRegistry } from "react-native";

export interface HtmlPageProps {
  source: string;
  title: string;
  mode: "screen" | "chat";
  scripts?: boolean;
  refreshData?: (() => Promise<JsonValue>) | undefined;
  refreshRequest?: number | undefined;
  onHeight?: (height: number) => void;
  onFailed?: () => void;
  onMessage?: (text: string) => void;
  quoteLabel?: string;
  coveredBottom?: number;
  onReady?: () => void;
  onQuote?: (text: string) => void;
  insets?: { top: number; bottom: number };
}

const pageView: typeof import("./html-page-view.native") | null = TurboModuleRegistry.get("RNCWebViewModule")
  ? require("./html-page-view.native")
  : null;
export const HtmlPage: ComponentType<HtmlPageProps> | null = pageView ? pageView.HtmlPageView : null;
