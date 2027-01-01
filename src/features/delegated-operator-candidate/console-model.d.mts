export const PROJECT_ID:string;
export type Field={key:string;label:string;type:string;min:number;max:number;nullable:boolean};
export type Plan={action:string;args:Readonly<Record<string,string|number|boolean|null>>;evidence:string|null;write:boolean};
export const ACTIONS:Readonly<Record<string,{label:string;write:boolean;fields:readonly Field[]}>>;
export function prepare(action:string,values:Record<string,string>,evidence?:string):Plan;
export function validateBefore(plan:Plan,before:any):void;
export function preflightCall(plan:Plan):{action:string;args:Record<string,string|number|boolean|null>};
export function verifyAfter(plan:Plan,before:any,receipt:any,after:any,history?:any):boolean;
export function setupOriginAllowed(origin:string):boolean;
