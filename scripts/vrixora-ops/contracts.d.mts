export const PROJECT_ID:string;
export const UUID:RegExp;
export const DELEGATED_RPC:Readonly<Record<string,string>>;
export const DELEGATED_READ_RPC:Readonly<Record<string,string>>;
export const DELEGATED_TRANSPORT_RPC:Readonly<Record<string,string>>;
export const DELEGATED_DIRECT_RPC:Readonly<Record<string,string>>;
export class OpsError extends Error{code:string;uncertain:boolean;requestKey?:string;constructor(code:string,options?:{uncertain?:boolean;requestKey?:string});}
