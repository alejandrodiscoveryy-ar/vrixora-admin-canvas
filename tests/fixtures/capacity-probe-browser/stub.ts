const calls: string[] = [];
(window as unknown as { probeCalls: string[] }).probeCalls = calls;
export function getSupabaseClient() {
  return {
    rpc(name: string) {
      calls.push(name);
      return {
        abortSignal(signal: AbortSignal) {
          return new Promise((resolve) => {
            const timer = setTimeout(
              () => resolve({ data: null, error: { code: "TEST_UNEXPECTED_TIMEOUT" } }),
              3000,
            );
            signal.addEventListener(
              "abort",
              () => {
                clearTimeout(timer);
                resolve({ data: null, error: { code: "TEST_ABORTED" } });
              },
              { once: true },
            );
          });
        },
      };
    },
  };
}
