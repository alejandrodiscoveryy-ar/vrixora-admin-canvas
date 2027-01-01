import {createFileRoute} from '@tanstack/react-router';
import {useState,useEffect} from 'react';
import {operatorBuildEnabled,operatorSetupBuildEnabled} from '@/features/delegated-operator-candidate/operator-api';
import {createOwnerAPI,type OwnerAPI} from '@/features/delegated-operator-candidate/owner-api';
import {createOwnerSetupAPI,type OwnerSetupAPI} from '@/features/delegated-operator-candidate/setup-api';
import {OwnerSetupConsole} from '@/features/delegated-operator-candidate/SetupConsole';
import {OwnerConsole} from '@/features/delegated-operator-candidate/OwnerConsole';
export const Route=createFileRoute('/admin/operador')({head:()=>({meta:[{title:'Vrixora · Acceso de operador'},{name:'robots',content:'noindex,nofollow'}]}),component:OwnerRoute});
function OwnerRoute(){
 const [api,setAPI]=useState<OwnerAPI|null>(null);
 const [setup,setSetup]=useState<OwnerSetupAPI|null>(null);
 useEffect(()=>{try{if(operatorSetupBuildEnabled())setSetup(createOwnerSetupAPI());else if(operatorBuildEnabled())setAPI(createOwnerAPI());}catch{/* unavailable, fail closed */}},[]);
 if(setup)return <OwnerSetupConsole api={setup}/>;
 if(!api)return <main className="operator-console"><h1>Gestión de operador deshabilitada</h1><p>No se han solicitado concesiones ni cambios de acceso.</p></main>;
 return <OwnerConsole api={api}/>;
}
