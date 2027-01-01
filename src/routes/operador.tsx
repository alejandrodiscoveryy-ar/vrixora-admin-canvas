import {createFileRoute} from '@tanstack/react-router';
import {useEffect,useState} from 'react';
import {createOperatorAPI,operatorBuildEnabled,operatorSetupBuildEnabled,type OperatorAPI} from '@/features/delegated-operator-candidate/operator-api';
import {createSetupAPI,type SetupAPI} from '@/features/delegated-operator-candidate/setup-api';
import {SetupConsole} from '@/features/delegated-operator-candidate/SetupConsole';
import {OperatorConsole} from '@/features/delegated-operator-candidate/OperatorConsole';
export const Route=createFileRoute('/operador')({head:()=>({meta:[{title:'Vrixora · Operador'},{name:'robots',content:'noindex,nofollow'}]}),component:OperatorRoute});
function OperatorRoute(){
 const [api,setAPI]=useState<OperatorAPI|null>(null);
 const [setup,setSetup]=useState<SetupAPI|null>(null);
 useEffect(()=>{if(operatorSetupBuildEnabled())setSetup(createSetupAPI());else if(operatorBuildEnabled())setAPI(createOperatorAPI());},[]);
 if(setup)return <SetupConsole api={setup}/>;
 if(!api)return <main className="operator-console"><h1>Consola de operación deshabilitada</h1><p>No se ha iniciado una sesión ni conectado el gateway.</p></main>;
 return <OperatorConsole api={api}/>;
}
