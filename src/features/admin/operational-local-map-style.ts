import type { StyleSpecification } from "mapbox-gl";
import { loadHavanaRoadGraph } from "./havana-road-graph";

// Existing SHA-verified, first-party OSM snapshot. No external tile, style,
// glyph or routing requests; the operational layers are added separately.
let loaded: Promise<StyleSpecification> | undefined;
export function loadOperationalLocalMapStyle(): Promise<StyleSpecification> {
  if (!loaded) loaded = loadHavanaRoadGraph().then(graph => {
    const groups = new Map<string, number[][][]>();
    const seen = new Set<number>();
    for (let i = 0; i < graph.to.length; i++) {
      const a = graph.from[i], b = graph.to[i];
      const key = Math.min(a,b) * graph.lat.length + Math.max(a,b);
      if (a === b || seen.has(key)) continue;
      seen.add(key);
      const p = graph.point(a), q = graph.point(b);
      const cell = `${Math.floor(p.lon * 60)}:${Math.floor(p.lat * 60)}`;
      const lines = groups.get(cell) ?? [];
      lines.push([[p.lon,p.lat],[q.lon,q.lat]]);
      groups.set(cell, lines);
    }
    return {
      version: 8, sources: { "havana-oadbl-roads": { type: "geojson", attribution: "© OpenStreetMap contributors · ODbL", data: {
        type: "FeatureCollection", features: [...groups.values()].map(coordinates => ({ type: "Feature", properties: {}, geometry: { type: "MultiLineString", coordinates } })),
      } } }, layers: [
        {id:"local-background",type:"background",paint:{"background-color":"#192731"}},
        {id:"local-roads",type:"line",source:"havana-oadbl-roads",paint:{"line-color":"#647784","line-opacity":0.85,"line-width":["interpolate",["linear"],["zoom"],7,0.25,11,0.7,15,1.5,18,3]}},
      ],
    } as StyleSpecification;
  }).catch(error => { loaded = undefined; throw error; });
  return loaded;
}
