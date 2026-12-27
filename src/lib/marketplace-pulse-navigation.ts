import { useCallback, useState } from "react";

type WalletFilter = "" | "has_available" | "no_available" | "reserved";
type CustomerSort = "points_desc" | "recent";

/** Only map to existing controls; no synthetic status groups or cohort filters. */
export function readPulseDestinationFilters(tab: string, search: Record<string, unknown>) {
  return {
    jobs: tab === "trabajos" && typeof search.estadoCarrera === "string" && ["all", "published", "settled"].includes(search.estadoCarrera)
      ? search.estadoCarrera === "all" ? "" : search.estadoCarrera : undefined,
    drivers: tab === "conductores" && typeof search.estadoConductor === "string" && ["all", "active"].includes(search.estadoConductor)
      ? search.estadoConductor === "all" ? "" : "active" : undefined,
    wallets: tab === "billeteras" && search.estadoBilletera === "all" ? "" as WalletFilter : undefined,
    incidents: tab === "incidencias" && search.estadoIncidencia === "open" ? "open" : undefined,
    customers: tab === "clientes" && search.ordenClientes === "recent" ? "recent" as CustomerSort : undefined,
  };
}

/** A link applies its existing filter synchronously on the entry render.
 * Subsequent manual filtering remains local. Ordinary navigation preserves
 * current filters. No intermediate unfiltered fetch is issued on the deep link. */
export function usePulseRouteFilter<T>(scope: string, initial: T | undefined, fallback: T): [T, (value: T) => void] {
  const [state, setState] = useState(() => ({ scope, value: initial ?? fallback }));
  const value = state.scope !== scope && initial !== undefined ? initial : state.value;
  if (state.scope !== scope) setState({ scope, value });
  const setValue = useCallback((next: T) => setState({ scope, value: next }), [scope]);
  return [value, setValue];
}
