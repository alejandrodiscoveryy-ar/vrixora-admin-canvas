import test from 'node:test';
import assert from 'node:assert/strict';
import {makeReadCatalog} from './catalog.mjs';
const projectId='11111111-1111-1111-1111-111111111111';
const id='22222222-2222-2222-2222-222222222222';
const p=(scopes)=>({projectId,accountId:'fixture',scopes});
const radar='diagnosticar_radar_carrera', quote='vrixora_asistencia_cotizacion';
const both=()=>makeReadCatalog({readPending:async()=>({projectId,rows:[]}),readRadar:async()=>{}});
test('discovery only shows configured tools allowed for the account',()=>{
  assert.deepEqual(both().list(p(['radar.read'])).map(x=>x.name),[radar]);
  assert.deepEqual(both().list(p(['asistencia.read'])).map(x=>x.name),[quote]);
  assert.equal(both().list(p(['radar.read','asistencia.read'])).length,2);
  assert.deepEqual(both().list(p([])),[]);
});
test('Guessing a tool name cannot gain permission or publish',async()=>{
  const c=makeReadCatalog({readRadar:async()=>assert.fail('should not read')});
  assert.deepEqual(await c.call({name:radar,principal:p(['asistencia.read']),args:{carrera_id:id}}),{result:'forbidden'});
  assert.deepEqual(await c.call({name:'publicar_carrera',principal:p(['radar.read']),args:{}}),{result:'unknown_tool'});
});
test('project supplied in chat is rejected before touching the reader',async()=>{
  const c=makeReadCatalog({readRadar:async()=>assert.fail('should not read')});
  assert.deepEqual(await c.call({name:radar,principal:p(['radar.read']),args:{carrera_id:id,proyecto_id:'other'}}),{result:'invalid_trip'});
});
test('existing radar reader uses the trusted project and only approved fields are returned',async()=>{
  const c=makeReadCatalog({readRadar:async(args)=>{
    assert.deepEqual(args,{proyecto_id:projectId,carrera_id:id});
    return {carrera_id:id,radar:{estado:'usado',evaluaciones_registradas:2},avisos:{abiertos:1,otro:'private'},private:'private'};
  }});
  const data=await c.call({name:radar,principal:p(['radar.read']),args:{carrera_id:id}});
  assert.equal(data.result,'found');assert.equal(data.avisos.abiertos,1);
  assert.equal(JSON.stringify(data).includes('private'),false);
});
test('private backend error is not emitted',async()=>{
  const c=makeReadCatalog({readRadar:async()=>{throw new Error('test private');}});
  assert.deepEqual(await c.call({name:radar,principal:p(['radar.read']),args:{carrera_id:id}}),{result:'unavailable'});
});
