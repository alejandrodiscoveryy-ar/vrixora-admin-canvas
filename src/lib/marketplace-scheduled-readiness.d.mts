type SessionReply = {
  data: { session: { user: { id: string } } | null };
  error?: unknown;
};

export function readScheduledAssignmentReadiness(options: {
  actorId: string | null;
  getSession: () => PromiseLike<SessionReply>;
  checkReady: () => PromiseLike<unknown>;
}): Promise<boolean>;

