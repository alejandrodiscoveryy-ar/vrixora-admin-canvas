import { useQuery } from "@tanstack/react-query";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { getSupabaseClient } from "@/lib/supabase";

export function useTuktukManualAccess(projectId: string, enabled: boolean) {
  const { user } = useSupabaseAuth();
  const result = useQuery({
    queryKey: ["tuktuk-manual-access", projectId, user?.id],
    enabled: Boolean(enabled && user?.id),
    staleTime: 0,
    gcTime: 0,
    retry: false,
    queryFn: async () => {
      const { data, error } = await getSupabaseClient().rpc("admin_can_read_tuktuk_manual_v1", { target_project_id: projectId });
      if (error) throw error;
      return data === true;
    },
  });
  return Boolean(enabled && user?.id && result.data === true && !result.isError);
}
