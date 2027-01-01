import React from 'react';
import {createRoot} from 'react-dom/client';
import {OperatorConsole} from '../src/features/delegated-operator-candidate/OperatorConsole';
import type {OperatorAPI} from '../src/features/delegated-operator-candidate/operator-api';
const company='00000000-0000-4000-8000-000000000001',actor='00000000-0000-4000-8000-000000000002';
let profile={company_id:company,contract_version:1,name:'Empresa fixture',contact:null};
let calls:any[]=[];(window as any).testCalls=calls;
const api:OperatorAPI={async actor(){return actor;},async signIn(){throw Error('Fixture never signs in');},async signOut(){},async call(a,op,args,rid){if(a!==actor||args.p_company!==company||!rid)throw Error('Wrong scope');calls.push({op,args,rid});if(op==='company-profile')return structuredClone(profile);if(op==='company-rename'){if(args.p_expected!==profile.contract_version)throw Error('Stale');profile={...profile,name:String(args.p_name),contract_version:2};return {company_id:company,version:2};}throw Error('Unexpected');}};
createRoot(document.getElementById('root')!).render(<OperatorConsole api={api}/>);
