import test from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { generateKeyPairSync } from "node:crypto";
import { registerHooks } from "node:module";

// The real EntryPoint + local HTTP bridge. Only SDK context and external fetch
// are substituted. No real network destination or credentials are accepted.
test("scheduled worker: HTTP, disabled/stale/current, fake FCM", async () => {
  const token = "fake-device-token";
  const kind = "marketplace_scheduled_assignment_reminder";
  const row = {id: 42, project_id: "synthetic-project", user_id: "synthetic-driver",
    kind, title: "TukTuk", body: "Prueba sintética", notification_date: "2026-12-17",
    data: {event_type: kind, scheduled_assignment_id: "synthetic-id", target_audience: "client"}, claim_id: "synthetic-lease", attempt_count: 1};
  const {privateKey} = generateKeyPairSync("rsa", {modulusLength: 2048, privateKeyEncoding: {format:"pem",type:"pkcs8"}, publicKeyEncoding: {format:"pem",type:"spki"}});
  const env = {TUKTUK_PUSH_DISPATCH_SECRET:"fixture-secret", FIREBASE_SERVICE_ACCOUNT_JSON:JSON.stringify({project_id:"fixture",client_email:"fixture@example.invalid",private_key:privateKey})};
  let current = false;
  const events = [];
  let driverFilters = {};
  const ok = (data = null) => ({data,error:null});
  const fakeAdmin = {
    async rpc(name,args){
      if(name==="enqueue_admin_marketplace_pending_alerts") return ok();
      if(name==="marketplace_customer_eltoque_push_claim") return ok([]);
      if(name==="claim_push_notification_batch"){ events.push(["claim",args.allowed_kinds.includes(kind)]); return ok(args.allowed_kinds.includes(kind)?[row]:[]); }
      if(name==="marketplace_scheduled_push_current"){
        assert.equal(args.p_claim_id,row.claim_id);
        assert.equal(args.p_project_id,row.project_id);
        assert.equal(args.p_notification_id,row.id);
        events.push(["validate",current]); return ok(current);
      }
      throw Error("Unexpected stub RPC: " + name);
    },
    from(table) {
      const filters = {};
      let values, kinds;
      const q = {select(){return q}, eq(key,value){filters[key]=value;return q}, in(key,list){kinds=list;return q},
        update(value){values=value;return q}, then(resolve,reject){
          return Promise.resolve().then(()=>{
            if(table==="push_device_tokens"){
              driverFilters=filters; events.push(["tokens"]);
              return ok([{id:1,token,platform:"android",job_alert_channel_version:1}]);
            }
            if(table==="notification_outbox" && values){events.push(["finish",values.delivery_status]);return ok();}
            if(table==="notification_outbox" && kinds){events.push(["count",kinds.includes(kind)]);return {...ok(),count:0};}
            throw Error("Unexpected stub table: " + table);
          }).then(resolve,reject);
        }};
      return q;
    },
  };
  const hooks = registerHooks({resolve(specifier,context,next){
    if(specifier==="npm:@supabase/server@1.5.2") return {url:"data:text/javascript,export const withSupabase=(_options,callback)=>request=>callback(request,{supabaseAdmin:globalThis.__scheduledPushFakeAdmin});",shortCircuit:true};
    return next(specifier,context);
  }});
  const fetchReal = globalThis.fetch;
  globalThis.__scheduledPushFakeAdmin = fakeAdmin;
  globalThis.Deno = {env:{get:(key)=>env[key],toObject:()=>({...env})}};
  globalThis.fetch = async (url, request) => {
    if(String(url)==="https://oauth2.googleapis.com/token") return Response.json({access_token:"fixture-access-token"});
    if(String(url)==="https://fcm.googleapis.com/v1/projects/fixture/messages:send"){
      const message=JSON.parse(request.body).message;
      assert.equal(message.token,token);
      assert.equal(message.data.event_type,kind);
      assert.equal(message.data.scheduled_assignment_id,row.data.scheduled_assignment_id);
      events.push(["fake-fcm"]);return Response.json({name:"fixture-message"});
    }
    throw Error("Blocked non-stub worker fetch: " + url);
  };
  const server=createServer(async (req,res)=>{
    try {
      let data="";for await (const piece of req) data+=piece;
      const w = req.url.endsWith("/on")?"on":"off";
      env.TUKTUK_SCHEDULED_ASSIGNMENT_PUSH_ENABLED=w==="on"?"true":"false";
      const path=new URL("../supabase/functions/send-push-notifications/index.ts?smoke="+w,import.meta.url);
      const {default:worker}=await import(path.href);
      const result=await worker.fetch(new Request("http://fixture.invalid"+req.url,{method:req.method,headers:req.headers,body:data||undefined}));
      res.writeHead(result.status,{"content-type":"application/json"}).end(await result.text());
    } catch(error){res.writeHead(500).end(String(error.stack||error));}
  });
  try {
    await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
    const base="http://127.0.0.1:"+server.address().port;
    const call=async (path,secret=env.TUKTUK_PUSH_DISPATCH_SECRET)=>{
      const r=await fetchReal(base+path,{method:"POST",headers:{"content-type":"application/json","x-tuktuk-dispatch-secret":secret},body:"{}"});
      const body=await r.text();assert.equal(r.status,secret===env.TUKTUK_PUSH_DISPATCH_SECRET?200:401,body);return JSON.parse(body);
    };
    await call("/off","bad-secret"); assert.deepEqual(events,[]);
    assert.equal((await call("/off")).claimed,0);
    assert.deepEqual(events.splice(0),[["claim",false],["count",false]]);
    assert.equal((await call("/on")).skipped,1);
    assert.deepEqual(events.splice(0),[["claim",true],["validate",false],["finish","skipped"],["count",true]]);
    current=true;
    assert.equal((await call("/on")).sent,1);
    assert.deepEqual(events,[["claim",true],["validate",true],["tokens"],["fake-fcm"],["finish","sent"],["count",true]]);
    assert.deepEqual(driverFilters,{project_id:row.project_id,user_id:row.user_id,enabled:true,app_scope:"client"});
  } finally {
    await new Promise(resolve=>server.close(resolve));
    globalThis.fetch=fetchReal; delete globalThis.Deno; delete globalThis.__scheduledPushFakeAdmin; hooks.deregister();
  }
});
