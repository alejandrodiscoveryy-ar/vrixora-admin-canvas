import type {Operation,OperationInputs,OperationResults} from './client.mjs';
export const WRITES:ReadonlySet<string>;
export const READS:ReadonlySet<string>;
export function stable(value:unknown):string;
export function createOpsEngine(config:{t:{verifyActor():Promise<unknown>;rpc(name:string,args?:Record<string,unknown>,requestKey?:string,authorizationReference?:string):Promise<unknown>;gateway(operation:string,args:Record<string,unknown>,authorizationReference?:string):Promise<unknown>};actorId:string;transportMode?:string;authorize(auth:unknown,actor:string,op:string,input:unknown):void}):{execute<K extends Operation>(op:K,input:OperationInputs[K],auth?:unknown):Promise<OperationResults[K]>};
