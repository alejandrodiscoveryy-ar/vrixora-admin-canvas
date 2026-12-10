import { useEffect } from "react";
import { useQueryClient, type QueryKey } from "@tanstack/react-query";
import { getSupabaseClient } from "@/lib/supabase";
import {
  getMarketplaceDirectoryDriverMedia,
  type MarketplaceDirectoryDriverMedia,
} from "@/lib/marketplace-map";

type DriverMedia = Record<string, MarketplaceDirectoryDriverMedia>;

function containsDriver(key: QueryKey, projectId: string, driverId: string): boolean {
  if (key[1] !== projectId) return false;
  if (key[0] === "marketplace-driver-directory-media") {
    return Array.isArray(key[2]) && key[2].includes(driverId);
  }
  return key[0] === "marketplace-driver-360-media" && key[2] === driverId;
}

// Only a private, permission-checked signal is broadcast. The image itself
// is always obtained through the existing authenticated media gateway.
export function useDriverPhotoCacheEvents(projectId: string, enabled: boolean) {
  const queryClient = useQueryClient();
  useEffect(() => {
    if (!enabled || !projectId) return;
    const client = getSupabaseClient();
    let stopped = false;
    const running = new Set<string>();
    const pending = new Set<string>();

    const refresh = async (driverId: string) => {
      if (running.has(driverId)) {
        pending.add(driverId);
        return;
      }
      running.add(driverId);
      try {
        do {
          pending.delete(driverId);
          const filter = {
            predicate: (query: { queryKey: QueryKey }) =>
              containsDriver(query.queryKey, projectId, driverId),
          };
          const queries = queryClient.getQueryCache().findAll(filter);
          // Inactive caches are merely marked stale. No background downloads.
          for (const query of queries) {
            if (!query.isActive()) {
              void queryClient.invalidateQueries({
                queryKey: query.queryKey, exact: true, refetchType: "none",
              });
            }
          }
          if (!queries.some((query) => query.isActive())) continue;

          try {
            const media = (await getMarketplaceDirectoryDriverMedia(projectId, [driverId]))[driverId];
            if (!media || stopped) continue;
            const affected = queryClient.getQueryCache().findAll(filter);
            for (const query of affected) {
              if (!query.isActive()) {
                void queryClient.invalidateQueries({
                  queryKey: query.queryKey, exact: true, refetchType: "none",
                });
                continue;
              }
              const key = query.queryKey;
              // If a batch has not loaded, let its initial request finish and
              // ask it to reconcile. Never replace a whole directory with one row.
              if (!query.state.data) {
                void queryClient.invalidateQueries({ queryKey: key, exact: true });
                continue;
              }
              // Prevent a pre-event batch response from overwriting the new portrait.
              await queryClient.cancelQueries({ queryKey: key, exact: true });
              if (stopped) return;
              const updatedAt = queryClient.getQueryState(key)?.dataUpdatedAt;
              queryClient.setQueryData<DriverMedia>(key, (old) => old ? {
                ...old,
                [driverId]: {
                  avatarUrl: media.avatarUrl,
                  googleAvatarUrl: media.googleAvatarUrl,
                  vehiclePhotos: old[driverId]?.vehiclePhotos ?? media.vehiclePhotos,
                },
              } : old, { updatedAt });
            }
          } catch {
            // The existing ten-minute refresh and user retry remain available.
            if (!stopped) void queryClient.invalidateQueries({ ...filter, refetchType: "none" });
          }
        } while (!stopped && pending.has(driverId));
      } finally {
        running.delete(driverId);
        pending.delete(driverId);
      }
    };

    const channel = client.channel(`tuktuk:driver-photo:${projectId}`, {
      config: { private: true },
    }).on("broadcast", { event: "driver_photo_changed" }, ({ payload }) => {
      const id = payload?.driver_user_id;
      if (!stopped && typeof id === "string" &&
          /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) {
        void refresh(id);
      }
    }).subscribe();

    return () => {
      stopped = true;
      pending.clear();
      void client.removeChannel(channel);
    };
  }, [projectId, enabled, queryClient]);
}
