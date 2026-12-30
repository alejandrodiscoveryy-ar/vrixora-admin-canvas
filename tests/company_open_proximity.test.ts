import {test,expect} from "bun:test";
import {readFileSync} from "node:fs";
import {gunzipSync} from "node:zlib";
import {createHash} from "node:crypto";
import {HavanaOpenIndex,distanceM,groupByProximity} from "../src/features/admin/havana-open-geocoder";
const bytes=readFileSync(new URL("../public/assets/empresas/havana-open-v1.json.gz",import.meta.url));
const index=new HavanaOpenIndex(JSON.parse(gunzipSync(bytes).toString("utf8")));
test("actual open Havana index is exact, public, and fails closed for unknown addresses",()=>{
 expect(createHash("sha256").update(bytes).digest("hex")).toBe("6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d");
 const block=index.locate("Calle I e/ 15 y 17, Vedado")!;
 expect(block.precision).toBe("block");expect(distanceM(block.point,{lat:23.14072,lon:-82.38874})).toBeLessThan(100);
 expect(index.locate("Infanta entre San Lázaro y Jovellar, Centro Habana")?.precision).toBe("block");
 expect(index.locate("Calle 23 # 100, Vedado")).toBeNull();
 expect(index.locate("Calle Inventada #9999, Havana")).toBeNull();
});
test("automatic clustering preserves exact keys, local span and stop count; no driving distance claims",()=>{
 const addresses=["Calle I e/ 15 y 17, Vedado","Calle 15 entre I y J, Vedado","Infanta entre San Lázaro y Jovellar, Centro Habana","Calle San Lázaro entre Infanta y Espada, Centro Habana"];
 const items=addresses.map((address,i)=>({key:"P"+i,location:index.locate(address)!}));
 const g=groupByProximity(items,null,2,850);
 expect(g.length).toBe(2);expect(g.flat().sort()).toEqual(["P0","P1","P2","P3"]);expect(g.every(x=>x.length<=2)).toBe(true);
 expect(g.some(x=>x.includes("P0")&&x.includes("P1"))).toBe(true);expect(g.some(x=>x.includes("P2")&&x.includes("P3"))).toBe(true);expect(groupByProximity([...items].reverse(),null,2,850)).toEqual(g);
 expect(()=>groupByProximity([items[0],items[0]],null)).toThrow();
});
