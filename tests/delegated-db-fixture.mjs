// Test databases only. Never accept a caller-supplied DSN, host, password or
// database. The optional real-PG mode is restricted to the ephemeral CI service.
import {randomUUID} from 'node:crypto';
import {pathToFileURL} from 'node:url';
const real=process.env.DELEGATED_TEST_PG17==='disposable-ci';
const p=process.env.DELEGATED_PGLITE_MODULE;
let PGlite,pgcrypto;
if(!real){
 if(!p)throw Error('DELEGATED_PGLITE_MODULE required');
 ({PGlite}=await import(p));
 ({pgcrypto}=await import(new URL('./contrib/pgcrypto.js',pathToFileURL(p))));
}else{
 if(!process.env.DELEGATED_TEST_PG_MODULE)throw Error('DELEGATED_TEST_PG_MODULE required');
 const {default:pg}=await import(process.env.DELEGATED_TEST_PG_MODULE);
 const connect=async database=>{const c=new pg.Client({host:'127.0.0.1',port:5432,user:'postgres',password:'fixture',database,connectionTimeoutMillis:5000,statement_timeout:20000});await c.connect();return c;};
 PGlite=class {
  constructor(){
   this.name='delegated_test_'+randomUUID().replaceAll('-','');
   this.sessions=[];
   this.ready=this.init();
  }
  async init(){
   this.admin=await connect('delegated_fixture_ci');
   const v=(await this.admin.query("select current_database() db,current_setting('server_version_num')::int v,to_regclass('public.projects') is null blank")).rows[0];
   if(v.db!=='delegated_fixture_ci'||v.v<170000||v.v>=180000||!v.blank)throw Error('NOT_DISPOSABLE_PG17');
   await this.admin.query('create database '+this.name);
   this.client=await connect(this.name);
  }
  async query(...args){await this.ready;return this.client.query(...args);}
  async exec(sql){return this.query(sql);}
  async newSession(){await this.ready;const c=await connect(this.name);this.sessions.push(c);return c;}
  async close(){
   await this.ready.catch(()=>{});
   for(const c of this.sessions)await c.end().catch(()=>{});
   if(this.client){await this.client.end();await this.admin.query('drop database '+this.name);}
   // Test files run sequentially in this empty disposable cluster, so remove
   // the fixture-global roles only after dropping the entire test database.
   if(this.client)await this.admin.query('drop role if exists authenticated,anon,service_role');
   if(this.admin)await this.admin.end();
  }
 };
}
export {PGlite,pgcrypto};
