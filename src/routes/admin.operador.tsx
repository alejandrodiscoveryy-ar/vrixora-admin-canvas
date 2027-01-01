import {createFileRoute} from '@tanstack/react-router';
import {useState,useEffect} from 'react';
import {operatorBuildEnabled} from '@/features/delegated-operator-candidate/operator-api';
import {createOwnerAPI,type OwnerAPI} from '@/features/delegated-operator-candidate/owner-api';
import {OwnerConsole} from '@/features/delegated-operator-candidate/OwnerConsole';
export const Route=createFileRoute('/admin/operador')({head:()=>({meta:[{title:'Vrixora · Acceso de operador'},{name:'robots',content:'noindex,nofollow'}]}),component:OwnerRoute});
function OwnerRoute(){
 const [api,setAPI]=useState<OwnerAPI|null>(null);
 useEffect(()=>{if(operatorBuildEnabled())try{setAPI(createOwnerAPI());}catch{/* unavailable, fail closed */}},[]);
 if(!api)return <main className="operator-console"><h1>Gestión de operador deshabilitada</h1><p>No se han solicitado concesiones ni cambios de acceso.</p></main>;
 return <OwnerConsole api={api}/>;
}
