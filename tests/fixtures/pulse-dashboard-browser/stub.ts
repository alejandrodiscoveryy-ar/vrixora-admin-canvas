// Synthetic data only, never a network or production database connection.
export const calls = { radar: 0, pulse: 0, fleet: 0 };
const today = { requested: 2, completed: 1, cancelled: 0, new_clients: 1 };
const week = { requested: 11, completed: 9, cancelled: 2, new_clients: 5 };
const month = { requested: 38, completed: 30, cancelled: 8, new_clients: 19 };
export const getSupabaseClient = () => ({
  rpc: async (method: string) => {
    if (method === "admin_get_marketplace_radar_readiness") {
      calls.radar += 1;
      return { data: { checked_at: "2026-01-01T12:00:00Z", working: 6, gps_recent: 5, gps_missing: 1, profile_ready: 10, profile_blocked: 2, radar_reachable: 5 }, error: null };
    }
    if (method === "admin_get_operational_pulse_v1") {
      calls.pulse += 1;
      return { data: {
        as_of_day: "2026-01-01", periods: { today, week, month },
        commissions: { generated: 12345, collected: 9876, pending_credit: 2469, promotional: 0, recycled_impulsa: 0, gross_jobs: 82300 },
        topups: { pending_count: 6, pending_amount: 7650, confirmed_count: 17, confirmed_net: 35000 },
      }, error: null };
    }
    if (method === "admin_get_company_commission_summary_v1") return {data:{currency:"USD",valuation_fx:{rate:970,source:"elTOQUE",updated_at:new Date().toISOString()},journal_count:2,delivered_confirmed:19,generated_usd_cents:950,collected_usd_cents:550,pending_confirmation_usd_cents:400,unrecorded_collection_journals:1,unconfirmed_journals:0,recorded_collection_journals:1},error:null};
    throw Error("Unexpected fixture RPC: " + method);
  },
});
export const supabaseServices = {
  marketplace: {
    listDrivers: async () => {
      calls.fleet += 1;
      return { items: [
        { userId: "synthetic-driver-a", displayName: "Conductor de prueba A", status: "active", vehicleId: "synthetic-vehicle-a", vehicleName: "Auto de prueba", vehicleCategoryCode: "light_car", isActiveAssignment: true, isAvailable: true, services: ["passenger"] },
        { userId: "synthetic-driver-b", displayName: "Conductor de prueba B", status: "active", vehicleId: "synthetic-vehicle-b", vehicleName: "Moto de prueba", vehicleCategoryCode: "motorcycle", isActiveAssignment: true, isAvailable: true, services: ["courier"] },
      ], nextCursor: null };
    },
  },
};
