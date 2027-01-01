import { useCallback, useEffect, useRef, useState } from "react";
import {
  createServerClockSample,
  currentServerTime,
  SERVER_CLOCK_MAX_RTT_MS,
  type ServerClockSample,
} from "./marketplace-server-clock";
import { getSupabaseClient } from "@/lib/supabase";

// Only active reservation panels read a clock. No project/customer information
// is transmitted and no device setting, timezone, or wall clock is changed.
export function useMarketplaceServerClock(active: boolean) {
  const sample = useRef<ServerClockSample | null>(null);
  const refreshRef = useRef<() => void>(() => undefined);
  const [state, setState] = useState<"syncing" | "ready" | "unavailable">("syncing");
  const [, setTick] = useState(0);
  const current = useCallback(() => active ? currentServerTime(sample.current, performance.now()) : null, [active]);
  const refresh = useCallback(() => refreshRef.current(), []);

  useEffect(() => {
    sample.current = null;
    if (!active) return;
    let disposed = false;
    let request: AbortController | null = null;

    const synchronize = (invalidate: boolean) => {
      if (disposed || document.visibilityState === "hidden") return;
      if (invalidate) {
        request?.abort();
        sample.current = null;
        setState("syncing");
      } else if (request) return;

      const controller = new AbortController();
      request = controller;
      const sent = performance.now();
      const timeout = window.setTimeout(() => {
        controller.abort();
        if (!disposed && request === controller) {
          request = null;
          sample.current = null;
          setState("unavailable");
          setTick(t => t + 1);
        }
      }, SERVER_CLOCK_MAX_RTT_MS);
      void (async () => {
        try {
          const { data, error } = await getSupabaseClient()
            .rpc("marketplace_server_time_v1", {})
            .abortSignal(controller.signal);
          if (disposed || request !== controller) return;
          const next = error || controller.signal.aborted
            ? null
            : createServerClockSample(data, sent, performance.now());
          sample.current = next;
          setState(next ? "ready" : "unavailable");
          setTick(t => t + 1);
        } catch {
          if (!disposed && request === controller) {
            sample.current = null;
            setState("unavailable");
          }
        } finally {
          window.clearTimeout(timeout);
          if (request === controller) request = null;
        }
      })();
    };

    refreshRef.current = () => synchronize(true);
    const becameVisible = () => {
      if (document.visibilityState === "visible") synchronize(true);
      else {
        request?.abort();
        request = null;
        sample.current = null;
        setState("syncing");
      }
    };
    const focused = () => synchronize(true);
    synchronize(true);
    const resync = window.setInterval(() => synchronize(false), 30_000);
    const tick = window.setInterval(() => {
      if (document.visibilityState !== "hidden") {
        // A render every second updates time bounds and invalidates stale samples.
        setTick(t => t + 1);
      }
    }, 1_000);
    window.addEventListener("focus", focused);
    document.addEventListener("visibilitychange", becameVisible);

    return () => {
      disposed = true;
      request?.abort();
      clearInterval(resync);
      clearInterval(tick);
      window.removeEventListener("focus", focused);
      document.removeEventListener("visibilitychange", becameVisible);
      sample.current = null;
      refreshRef.current = () => undefined;
    };
  }, [active]);

  const now = current();
  return { now, current, refresh, syncing: now === null && state === "syncing" };
}
