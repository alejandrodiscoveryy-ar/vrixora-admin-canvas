import type { LineLayerSpecification } from "mapbox-gl";

// Same approved route profile as TukTuk Conductor and Cliente.
// Keep pickup cyan and trip gold; inactive lines stay distinguishable.
export const marketplaceRouteStyle = {
  trip: "#FFD54A",
  pickup: "#28C7FF",
  outline: "#324250",
  activeWidth: 3.5,
  inactiveWidth: 2.5,
  borderWidth: 0.5,
  emissiveStrength: 1,
} as const;

export function marketplaceRoutePaint(
  segment: "pickup" | "trip",
  selected: boolean,
): NonNullable<LineLayerSpecification["paint"]> {
  return {
    "line-color": marketplaceRouteStyle[segment],
    "line-width": selected ? marketplaceRouteStyle.activeWidth : marketplaceRouteStyle.inactiveWidth,
    "line-opacity": selected ? 1 : 0.88,
    "line-emissive-strength": marketplaceRouteStyle.emissiveStrength,
    "line-border-color": marketplaceRouteStyle.outline,
    "line-border-width": marketplaceRouteStyle.borderWidth,
  };
}
