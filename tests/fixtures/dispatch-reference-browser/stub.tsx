const actors = {owner:"20000000-0000-0000-0000-000000000001",operator:"20000000-0000-0000-0000-000000000002"};
const actor = new URLSearchParams(location.search).get("actor")==="operator"?actors.operator:actors.owner;
export const useSupabaseAuth=()=>({user:{id:actor},loading:false});
export const getSupabaseClient=()=>({
  auth:{getSession:async()=>({data:{session:{user:{id:actor}}},error:null})},
  rpc:async(name:string,args:Record<string,unknown>)=>fetch("/__fixture/rpc",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({actor,name,args})}).then(r=>r.json()),
});
