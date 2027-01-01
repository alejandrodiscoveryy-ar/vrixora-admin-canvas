import type { MarketplaceDriverRecordSummary } from "./services/types";
export function parseDriverActivitySummary(raw: Record<string, unknown>): MarketplaceDriverRecordSummary;
export function driverFulfillment(summary: MarketplaceDriverRecordSummary | null): {
  completed: number;
  resolved: number;
  percent: number | null;
} | null;
