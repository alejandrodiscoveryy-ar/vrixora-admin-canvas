import {useState} from "react";
import {createRoot} from "react-dom/client";
import {CompanySpreadsheetImport} from "../src/features/empresas-candidate/CompanySpreadsheetImport";
import type {Delivery} from "../src/features/empresas-candidate/portal-model";
function Fixture(){const [items,setItems]=useState<Delivery[]>([]);return <main><CompanySpreadsheetImport existing={items} example onAdd={rows=>{setItems(old=>[...old,...rows]);return true}}/><output aria-label="Paquetes incorporados">{JSON.stringify(items)}</output></main>}
createRoot(document.getElementById("root")!).render(<Fixture/>);
