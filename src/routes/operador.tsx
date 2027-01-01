import {createFileRoute} from '@tanstack/react-router';
import {useEffect,useState} from 'react';
import {createOperatorAPI,operatorBuildEnabled,type OperatorAPI} from '@/features/delegated-operator-candidate/operator-api';
import {OperatorConsole} from '@/features/delegated-operator-candidate/OperatorConsole';
export const Route=createFileRoute('/operador')({head:()=>({meta:[{title:'Vrixora · Operador'},{name:'robots',content:'noindex,nofollow'}]}),component:OperatorRoute});
function OperatorRoute(){
 const [api,setAPI]=useState<OperatorAPI|null>(null);
 useEffect(()=>{if(operatorBuildEnabled())setAPI(createOperatorAPI());},[]);
 if(!api)return <main className="operator-console"><h1>Consola de operación deshabilitada</h1><p>No se ha iniciado una sesión ni conectado el gateway.</p></main>;
 return <OperatorConsole api={api}/>;
}
