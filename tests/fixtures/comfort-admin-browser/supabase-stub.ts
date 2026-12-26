const params = new URLSearchParams(window.location.search);
type RpcCall = { name: string; args: Record<string, unknown> };
const calls: RpcCall[] = [];
Object.assign(window, { comfortFixtureCalls: calls });
let review: Record<string, unknown> = {
  approved: false, review_approved: false, reason: null, reviewed_at: null, evidence_type: null,
  photo_reviewed: false, model_year_reviewed: false, visually_good_condition: false,
};
let settings: Record<string, unknown> = {
  enabled: false, ready: false, runtime_certified: false, tariff_configured: false,
  tariff_active: false, eligible_count: 0, tariff: null,
};
export function getSupabaseClient() {
  return {
    rpc: async (name: string, args: Record<string, unknown>) => {
      calls.push({ name, args });
      if (params.get("error") === "schema") return { data: null, error: new Error("RPC unavailable") };
      switch (name) {
        case "admin_get_marketplace_vehicle_comfort": return { data: { ...review }, error: null };
        case "admin_get_marketplace_comfort_settings": return { data: { ...settings }, error: null };
        case "admin_set_marketplace_vehicle_comfort":
          review = { ...review, ...args.target_checks as object, approved: args.target_approved, review_approved: args.target_approved, reason: args.target_reason, reviewed_at: "2026-12-26T15:00:00Z" };
          settings = { ...settings, eligible_count: args.target_approved ? 1 : 0 };
          return { data: { ...review }, error: null };
        case "admin_publish_marketplace_comfort_tariff":
          settings = { ...settings, tariff_configured: true, tariff: Object.fromEntries(
            Object.entries(args).filter(([key]) => key.endsWith("_usd")).map(([key, value]) => [key.replace(/^target_/, ""), value]),
          ) };
          return { data: {}, error: null };
        default:
          throw new Error("Unexpected or unsafe fixture mutation: " + name);
      }
    },
  };
}
