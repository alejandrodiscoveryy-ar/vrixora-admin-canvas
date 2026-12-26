import { useQuery } from "@tanstack/react-query";
import { CalendarClock, MapPin } from "lucide-react";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { getSupabaseClient } from "@/lib/supabase";

export type OperationalOfferPoint = { lat: number; lon: number };
export type OperationalOpenOffer = {
  id: string; dispatch_reference?: string | null; pickup_at: string; pickup_local: string;
  claim_deadline: string; deadline_local: string; price_cup: number; passenger_count: number;
  vehicle_code: string; origin_area: string; destination_area: string;
  origin: OperationalOfferPoint; destination: OperationalOfferPoint; waypoints: OperationalOfferPoint[];
  distance_km: number; duration_minutes: number;
};
export const operationalOpenOffersKey = (projectId: string) => ["marketplace-operational-open-offers", projectId];
export function useOperationalOpenOffers(projectId: string, enabled: boolean) {
  const { user, loading } = useSupabaseAuth();
  const actorId = user?.id ?? null;
  const authorized = enabled && !loading && !!actorId;
  // Cache identity and verify both ends of each async RPC: a previous user's
  // readiness or precise coordinates must not survive account switching.
  const assertActorSession = async () => {
    const session = await getSupabaseClient().auth.getSession();
    if (!actorId || session.error || session.data.session?.user?.id !== actorId)
      throw new Error("No se confirmó la sesión de ofertas programadas.");
  };
  const ready = useQuery({
    queryKey: ["marketplace-operational-open-offers-ready", projectId, actorId],
    queryFn: async () => {
      await assertActorSession();
      const { data, error } = await getSupabaseClient().rpc("admin_marketplace_open_scheduled_ready", { p_project_id: projectId });
      await assertActorSession();
      if (error) throw error;
      return data === true;
    },
    enabled: authorized, staleTime: 0, gcTime: 0, placeholderData: undefined, retry: false, refetchOnWindowFocus: false,
  });
  const mayRead = authorized && ready.data === true && !ready.isError;
  const offers = useQuery({
    queryKey: [...operationalOpenOffersKey(projectId), actorId],
    queryFn: async () => {
      await assertActorSession();
      const { data, error } = await getSupabaseClient().rpc("admin_list_marketplace_operational_open_scheduled_offers", { p_project_id: projectId });
      await assertActorSession();
      if (error) throw error;
      if (!Array.isArray(data)) throw new Error("Ofertas programadas no disponibles");
      return data as unknown as OperationalOpenOffer[];
    },
    enabled: mayRead,
    staleTime: 15_000, gcTime: 0, placeholderData: undefined, refetchInterval: mayRead ? 30_000 : false,
    refetchIntervalInBackground: false, refetchOnWindowFocus: false, retry: false,
  });
  const rows = mayRead && !offers.isError
    ? (offers.data ?? []).filter(offer => Date.parse(offer.pickup_at) > Date.now() && Date.parse(offer.claim_deadline) > Date.now())
    : [];
  return { rows, unavailable: authorized && (ready.isError || (ready.data === true && offers.isError)) };
}
const vehicleLabels: Record<string,string> = { motorcycle: "Moto", bicitaxi: "Bicitaxi", tricycle: "Triciclo", light_car: "Auto" };
export function OperationalOfferCard({offer, focused = false, onFocus}: {offer: OperationalOpenOffer; focused?: boolean; onFocus: () => void}) {
  return <article className={"min-w-0 rounded-xl border p-3 space-y-2 " + (focused ? "border-cyan-400/60 bg-cyan-500/15" : "border-cyan-400/25 bg-background/40")} aria-label={"Oferta programada " + (offer.dispatch_reference ?? offer.pickup_local)}>
    <div className="flex flex-wrap items-center justify-between gap-2">
      <span className="inline-flex items-center gap-1 text-xs font-semibold text-cyan-200"><CalendarClock className="h-4 w-4"/> Publicada · programada</span>
      {offer.dispatch_reference ? <span className="text-xs font-semibold">{offer.dispatch_reference}</span> : null}
    </div>
    <p className="text-sm font-semibold">{offer.pickup_local} (Cuba) · {Number(offer.price_cup).toLocaleString("es-CU")} CUP</p>
    <p className="text-xs text-muted-foreground">{vehicleLabels[offer.vehicle_code] ?? offer.vehicle_code} · {offer.passenger_count} pasajeros · {offer.waypoints.length} paradas</p>
    <p className="text-xs">{offer.origin_area} → {offer.destination_area}</p>
    <p className="text-xs text-muted-foreground">Disponible a compatibles · sin conductor asignado</p>
    <button type="button" className="inline-flex items-center gap-1 rounded-lg border border-cyan-400/30 p-2 text-xs text-cyan-200" aria-pressed={focused} onClick={onFocus}><MapPin className="h-4 w-4"/> Ver oferta en mapa</button>
  </article>;
}
