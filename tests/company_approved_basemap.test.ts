import {describe,expect,test} from "bun:test";
import {approvedCompanyBasemapConfig,coarsenCompanyMapBounds,companyBasemapResourceAllowed,companyMapViewBoxPoint,validCompanyMapBounds,COMPANY_APPROVED_MAP_STYLE} from "../src/features/empresas-candidate/company-approved-basemap-model";
describe("approved basemap public boundary",()=>{
 test("exact approved style and public pk only",()=>{
  const token="pk.synthetic-fixture";
  const config=approvedCompanyBasemapConfig({accessToken:token,mapStyle:COMPANY_APPROVED_MAP_STYLE});
  expect(config?.style).toBe("mapbox://styles/"+COMPANY_APPROVED_MAP_STYLE);
  expect(approvedCompanyBasemapConfig({accessToken:token,mapStyle:"mapbox://styles/"+COMPANY_APPROVED_MAP_STYLE})).toEqual(config);
  expect(approvedCompanyBasemapConfig({accessToken:"sk.invalid",mapStyle:COMPANY_APPROVED_MAP_STYLE})).toBeNull();
  expect(approvedCompanyBasemapConfig({accessToken:token,mapStyle:"mapbox/dark-v11"})).toBeNull();
  expect(approvedCompanyBasemapConfig({accessToken:token,mapStyle:COMPANY_APPROVED_MAP_STYLE+"?extra=1"})).toBeNull();
 });
 test("outward public grid does not clip Havana extent",()=>{
  const input={minX:-82.3698,maxX:-82.3521,minY:23.1012,maxY:23.1184},b=coarsenCompanyMapBounds(input);
  expect(validCompanyMapBounds(b)).toBe(true);
  expect(b.minX).toBeLessThanOrEqual(input.minX);expect(b.maxX).toBeGreaterThanOrEqual(input.maxX);
  expect(b.minY).toBeLessThanOrEqual(input.minY);expect(b.maxY).toBeGreaterThanOrEqual(input.maxY);
  expect(b).toEqual({minX:-82.37,maxX:-82.35,minY:23.1,maxY:23.12});
  expect(validCompanyMapBounds({...b,maxY:95})).toBe(false);
 });
 test("default xMidYMid meet compensates letterbox",()=>{
  expect(companyMapViewBoxPoint(500,250,1000,500,640,420)[0]).toBeCloseTo(320);expect(companyMapViewBoxPoint(500,250,1000,500,640,420)[1]).toBeCloseTo(210);
  expect(companyMapViewBoxPoint(320,210,640,420,640,420)).toEqual([320,210]);
  expect(companyMapViewBoxPoint(195,300,390,600,640,420)[0]).toBeCloseTo(320);expect(companyMapViewBoxPoint(195,300,390,600,640,420)[1]).toBeCloseTo(210);
  expect(companyMapViewBoxPoint(2,0,100,100,100,50)).toEqual([2,-25]);
 });
 test("only map resources on exact approved Mapbox hosts",()=>{
  expect(companyBasemapResourceAllowed("https://api.mapbox.com/styles/v1/account/style","Style")).toBe(true);
  expect(companyBasemapResourceAllowed("https://api.mapbox.com/fonts/v1/account/font/0-255.pbf","Glyphs")).toBe(true);
  expect(companyBasemapResourceAllowed("https://a.tiles.mapbox.com/v4/mapbox.streets/10/1/2.vector.pbf","Tile")).toBe(true);
  expect(companyBasemapResourceAllowed("https://api.mapbox.com/styles/v1/mapbox/standard/iconset.pbf","Iconset")).toBe(true);
  expect(companyBasemapResourceAllowed("https://api.mapbox.com/raster/v1/fixture/10/1/2.webp","Tile")).toBe(true);
  expect(companyBasemapResourceAllowed("https://api.mapbox.com/rasterarrays/v1/fixture/10/1/2.pbf","Tile")).toBe(true);
  for(const [url,t] of [["https://api.mapbox.com/styles/v1/mapbox/standard/unrelated.json","Iconset"],["https://api.mapbox.com/raster/v1/fixture/10/1/2.webp","Source"],["https://api.mapbox.com/models/v1/fixture","Model"],["https://api.mapbox.com/3dtiles/v1/fixture","Tile"],["https://api.mapbox.com/styles/v1/mapbox/standard/iconset.pbf","Unknown"],["https://evil.example/v4/tile","Tile"],["https://api.mapbox.com.evil.example/v4/tile","Tile"],["https://api.mapbox.com/directions/v5/coordinates","Source"],["https://api.mapbox.com/geocoding/v5/place","Source"],["https://events.mapbox.com/events/v2","Unknown"],["http://api.mapbox.com/v4/tile","Tile"],["https://api.mapbox.com/v4/tile","Unknown"]]){
   expect(companyBasemapResourceAllowed(url,t)).toBe(false);
  }
 });
});
