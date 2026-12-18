import test from "node:test";
import assert from "node:assert/strict";
import { readScheduledAssignmentReadiness } from "../src/lib/marketplace-scheduled-readiness.mjs";

const session = (id) => ({ data: { session: id ? { user: { id } } : null }, error: null });
function deferred() {
  let resolve;
  const promise = new Promise((done) => { resolve = done; });
  return { promise, resolve };
}

test("sin actor no consulta sesión ni RPC", async () => {
  const unexpected = () => { throw new Error("unexpected call"); };
  assert.equal(await readScheduledAssignmentReadiness({
    actorId: null, getSession: unexpected, checkReady: unexpected,
  }), false);
});

test("una sesión distinta impide consultar readiness", async () => {
  assert.equal(await readScheduledAssignmentReadiness({
    actorId: "pilot",
    getSession: async () => session("other"),
    checkReady: () => { throw new Error("RPC must not run"); },
  }), false);
});

test("el servidor autoriza únicamente con booleano true y sesión coincidente", async () => {
  for (const reply of [true, false, null, "true", 1]) {
    assert.equal(await readScheduledAssignmentReadiness({
      actorId: "pilot",
      getSession: async () => session("pilot"),
      checkReady: async () => reply,
    }), reply === true);
  }
});

test("una respuesta tardía de A no autoriza a B", async () => {
  let current = "pilot-A";
  const requested = deferred();
  const response = deferred();
  const oldReadiness = readScheduledAssignmentReadiness({
    actorId: "pilot-A",
    getSession: async () => session(current),
    checkReady: () => { requested.resolve(); return response.promise; },
  });
  await requested.promise;
  current = "nonpilot-B";
  const newReadiness = await readScheduledAssignmentReadiness({
    actorId: "nonpilot-B",
    getSession: async () => session(current),
    checkReady: async () => false,
  });
  response.resolve(true);
  assert.equal(await oldReadiness, false);
  assert.equal(newReadiness, false);
});

test("logout mientras el RPC está pendiente descarta su aprobación", async () => {
  let current = "pilot";
  const requested = deferred();
  const response = deferred();
  const readiness = readScheduledAssignmentReadiness({
    actorId: "pilot",
    getSession: async () => session(current),
    checkReady: () => { requested.resolve(); return response.promise; },
  });
  await requested.promise;
  current = null;
  response.resolve(true);
  assert.equal(await readiness, false);
});

test("el cambio de cuenta durante la lectura inicial evita el RPC", async () => {
  const initial = deferred();
  const readiness = readScheduledAssignmentReadiness({
    actorId: "pilot-A",
    getSession: () => initial.promise,
    checkReady: () => { throw new Error("RPC must not run"); },
  });
  initial.resolve(session("nonpilot-B"));
  assert.equal(await readiness, false);
});

test("un error al verificar sesión no permite readiness", async () => {
  for (const errorOnRead of [1, 2]) {
    let reads = 0;
    assert.equal(await readScheduledAssignmentReadiness({
      actorId: "pilot",
      getSession: async () => ++reads === errorOnRead
        ? { ...session("pilot"), error: new Error("auth unavailable") }
        : session("pilot"),
      checkReady: async () => true,
    }), false);
  }
});

test("los fallos de RPC se propagan para cerrar la query como error", async () => {
  await assert.rejects(readScheduledAssignmentReadiness({
    actorId: "pilot",
    getSession: async () => session("pilot"),
    checkReady: async () => { throw new Error("RPC unavailable"); },
  }), /RPC unavailable/);
});

