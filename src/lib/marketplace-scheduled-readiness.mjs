function sessionMatchesActor(result, actorId) {
  return !result?.error && result?.data?.session?.user?.id === actorId;
}

// Match the authenticated actor on both sides of the server's readiness check.
// The caller owns the query key; a late result must remain under its actor.
export async function readScheduledAssignmentReadiness({ actorId, getSession, checkReady }) {
  if (!actorId) return false;
  if (!sessionMatchesActor(await getSession(), actorId)) return false;
  const ready = await checkReady();
  return sessionMatchesActor(await getSession(), actorId) && ready === true;
}

