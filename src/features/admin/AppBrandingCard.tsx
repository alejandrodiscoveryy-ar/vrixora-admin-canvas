import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Image as ImageIcon, Loader2, Save, Upload, X } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { SectionCard } from "@/components/admin/SectionCard";
import { readPublishedOpaqueBackground, requireTransparentArtwork } from "@/lib/app-brand-preview.mjs";
import { readImageDimensions } from "@/lib/image-file";
import { projectIconVariantUrl } from "@/lib/project-icon-variants";
import { requireOnline } from "@/lib/pwa";
import { supabaseServices } from "@/lib/services";
import { getSupabaseClient } from "@/lib/supabase";

const APPS = [
  { key: "vrixora", label: "Vrixora" },
  { key: "cliente", label: "TukTuk Cliente" },
  { key: "conductor", label: "TukTuk Conductor" },
] as const;
type AppKey = (typeof APPS)[number]["key"];
const ASSETS = [
  { key: "exterior", title: "Icono exterior", note: "Favicon, instalación y próxima compilación Android." },
  { key: "logo", title: "Logo completo", note: "Marca y bienvenida." },
  { key: "startup", title: "Imagen de arranque", note: "Pantalla de apertura." },
  { key: "mascot", title: "Mascota interior", note: "Fechas especiales; no modifica el icono." },
] as const;
type AssetKey = (typeof ASSETS)[number]["key"];
type AssetRow = { asset_key: AssetKey; object_path: string; revision: number };
type Draft = { app: AppKey; key: AssetKey; url: string; path: string; revision: number };
const CLIENT_ICON = "https://www.vrixora.com/cliente/tuk/icons/Icon-512.png";
const VRIXORA_ICON = "https://www.vrixora.com/vrixora-symbol.png";
const VRIXORA_LOGO = "https://www.vrixora.com/vrixora-logo-completo.svg";

function currentAssetUrl(row?: AssetRow): string | undefined {
  return row && getSupabaseClient().storage.from("project-branding").getPublicUrl(row.object_path).data.publicUrl;
}

function uploadObjectPath(url: string, projectId: string): string {
  const parsed = new URL(url);
  const expected = getSupabaseClient().storage.from("project-branding").getPublicUrl(projectId).data.publicUrl;
  const prefix = new URL(expected);
  const base = prefix.pathname.replace(/\/?$/, "/");
  if (parsed.origin !== prefix.origin || !parsed.pathname.startsWith(base)) {
    throw new Error("El recurso no pertenece al proyecto.");
  }
  return projectId + "/" + decodeURIComponent(parsed.pathname.slice(base.length));
}

export default function AppBrandingCard({
  projectId, canManage, legacyLogo, legacyIcon, iconBackground,
}: { projectId: string; canManage: boolean; legacyLogo: string; legacyIcon: string; iconBackground: string }) {
  const [app, setApp] = useState<AppKey>("conductor");
  const [draft, setDraft] = useState<Draft | null>(null);
  const queryClient = useQueryClient();
  const [backgroundOverride, setBackgroundOverride] = useState<{ app: AppKey; source?: string; color: string } | null>(null);
  const queryKey = ["app-branding-v1", projectId, app] as const;
  const assets = useQuery({
    queryKey,
    queryFn: async () => {
      const {data, error} = await getSupabaseClient().rpc("get_public_app_brand_assets_v1", {
        target_project_id: projectId, target_app_key: app,
      });
      if (error) throw error;
      return (data ?? []) as AssetRow[];
    },
    staleTime: 60_000,
    retry: false,
  });

  const savedExteriorUrl = currentAssetUrl(assets.data?.find(row => row.asset_key === "exterior"));
  const actualBackground = useQuery({
    queryKey: ["app-brand-background-v1", app, savedExteriorUrl],
    queryFn: () => readPublishedOpaqueBackground(projectIconVariantUrl(savedExteriorUrl!, "maskable-192.png")),
    enabled: Boolean(savedExteriorUrl), staleTime: Infinity, retry: false,
  });
  const background = backgroundOverride?.app === app && backgroundOverride.source === savedExteriorUrl
    ? backgroundOverride.color : savedExteriorUrl ? actualBackground.data ?? null : iconBackground;
  const setBackground = (color: string) => setBackgroundOverride({ app, source: savedExteriorUrl, color });
  const upload = useMutation({
    mutationFn: async ({ file, key, targetApp, revision }: { file: File; key: AssetKey; targetApp: AppKey; revision: number }) => {
      if (!canManage || !assets.isSuccess) throw new Error("No está disponible la edición de marca.");
      if (file.size > 2 * 1024 * 1024 || file.size === 0) throw new Error("El archivo debe tener hasta 2 MB.");
      if (key === "exterior" ? file.type !== "image/png" : !["image/png", "image/webp"].includes(file.type)) {
        throw new Error(key === "exterior" ? "Usa PNG." : "Usa PNG o WEBP.");
      }
      const {width, height} = await readImageDimensions(file);
      if (key === "exterior" && (width !== 1024 || height !== 1024)) throw new Error("El icono debe medir 1024 × 1024.");
      if (key === "logo" && (width / height < 2 || width / height > 3)) throw new Error("El logo debe tener proporción horizontal de 2:1 a 3:1.");
      if (width < 128 || height < 128 || width > 2048 || height > 2048) throw new Error("Usa dimensiones de 128 a 2048 píxeles.");
      if (targetApp !== "vrixora" && key !== "exterior") await requireTransparentArtwork(file);
      if (key === "exterior" && !background) throw new Error("Elige el fondo de las variantes antes de cargar el icono.");
      const url = await supabaseServices.projects.uploadBrandAsset(projectId, key === "exterior" ? "favicon" : "logo", file, {iconBackgroundColor: background ?? iconBackground});
      return {app: targetApp, key, url, path: uploadObjectPath(url, projectId), revision};
    },
    onSuccess: setDraft,
    onError: (error) => toast.error(error instanceof Error ? error.message : "No se pudo preparar la imagen."),
  });

  const save = useMutation({
    mutationFn: async (pending: Draft) => {
      if (!canManage || !assets.isSuccess) throw new Error("No está disponible la edición de marca.");
      await requireOnline("Guardar la identidad visual");
      const {error} = await getSupabaseClient().rpc("admin_save_app_brand_asset_v1", {
        target_project_id: projectId, target_app_key: pending.app, target_asset_key: pending.key,
        target_object_path: pending.path, expected_revision: pending.revision,
      });
      if (error) throw error;
      return pending;
    },
    onSuccess: async (pending) => {
      setDraft(null);
      await queryClient.invalidateQueries({queryKey: ["app-branding-v1", projectId, pending.app]});
      toast.success("Recurso de marca guardado.");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "No se pudo guardar; revisa e intenta nuevamente."),
  });

  const locked = upload.isPending || save.isPending;
  const available = ASSETS.filter(({key}) =>
    app === "vrixora" ? key === "exterior" || key === "logo" :
    app === "cliente" ? key !== "mascot" : true);
  const fallback = (key: AssetKey) => {
    if (app === "conductor") return key === "logo" ? legacyLogo : legacyIcon;
    if (app === "cliente") return key === "exterior" || key === "startup" ? CLIENT_ICON : "";
    return key === "exterior" ? VRIXORA_ICON : key === "logo" ? VRIXORA_LOGO : "";
  };

  return (
    <SectionCard density="compact" appearance="premium" title="Marca e identidad visual" module="configuracion"
      actions={<div role="group" aria-label="Identidad de aplicación" className="flex flex-wrap gap-1.5">
        {APPS.map(({key, label}) => (
          <Button key={key} type="button" variant={app === key ? "default" : "outline"} size="sm"
            aria-pressed={app === key} disabled={locked || Boolean(draft)} onClick={() => { setApp(key); setBackgroundOverride(null); }}>
            {label}
          </Button>
        ))}
      </div>}
    >
      {assets.isError && <p role="alert" className="text-sm text-text-secondary">Catálogo de marca aún no disponible. Se conservan los recursos actuales; no se pueden publicar cambios.</p>}
      {assets.isLoading && <p role="status" className="text-sm text-text-secondary">Cargando recursos…</p>}
      <div className="grid min-w-0 gap-3 lg:grid-cols-2">
        {available.map(({key, title, note}) => {
          const saved = assets.data?.find((row) => row.asset_key === key);
          const pending = draft?.app === app && draft.key === key ? draft : null;
          const source = pending?.url ?? currentAssetUrl(saved) ?? fallback(key);
          const preview = key === "exterior" && (pending || saved) ? projectIconVariantUrl(source, "android-launcher-192.png") : source;
          const inputId = `brand-${app}-${key}`;
          return <div key={key} className="min-w-0 rounded-[var(--radius-compact)] border border-border-default bg-surface-2/55 p-3">
            <div className="flex gap-3 items-center">
              <div className={`flex h-20 shrink-0 items-center justify-center overflow-hidden rounded-[var(--radius-control)] border border-border-default bg-surface-3/70 p-2 ${key === "logo" ? "w-28 sm:w-36" : "w-20"}`}>
                {preview ? <img src={preview} alt={title} className="h-full w-full object-contain" /> : <ImageIcon aria-label="Recurso integrado o no configurado" className="size-6 text-text-tertiary" />}
              </div>
              <div className="min-w-0 flex-1 space-y-1">
                <p className="text-sm font-semibold text-text-primary">{title}</p>
                <p className="text-xs text-text-secondary">{pending ? "Vista previa sin guardar" : saved ? "Personalizado" : source ? "Identidad actual" : key === "mascot" ? "Sin configurar" : "Diseño integrado"}</p>
                <p className="text-xs text-text-secondary">{note}</p>
              </div>
            </div>
            {key === "exterior" && preview && <div className="mt-3 flex gap-3" aria-label="Variantes del icono">
              {(["android-launcher-192.png","round-192.png","maskable-192.png"] as const).map((variant,i) =>
                <div key={variant} className="text-center text-xs text-text-secondary"><img alt="" src={saved || pending ? projectIconVariantUrl(source,variant) : preview} className={`mx-auto size-11 object-contain border border-border-default bg-surface-3/70 ${i === 1 ? "rounded-full" : i === 2 ? "rounded-xl" : ""}`} />{["Cuadrado","Círculo","Redondeado"][i]}</div>
              )}
            </div>}
            {key === "exterior" && (background ? <label className="mt-2 flex items-center gap-2 text-xs text-text-secondary">Fondo de las variantes <Input type="color" value={background} disabled={locked || Boolean(draft) || !canManage} onChange={(event) => setBackground(event.target.value)} className="h-10 w-16" /><span>{background}</span></label> : <div className="mt-2 flex flex-wrap items-center gap-2 text-xs text-text-secondary"><span>{actualBackground.isFetching ? "Comprobando fondo publicado…" : "Fondo publicado no comprobado."}</span>{!actualBackground.isFetching && canManage && <Button type="button" size="sm" variant="outline" disabled={locked || Boolean(draft)} onClick={() => setBackground(iconBackground)}>Elegir nuevo fondo</Button>}</div>)}
            {app !== "vrixora" && key !== "exterior" && <p className="mt-2 text-xs text-text-secondary">PNG o WEBP con fondo transparente.</p>}
            <div className="mt-3 flex flex-wrap items-center gap-2">
              {pending ? <><Button type="button" size="sm" disabled={locked} onClick={() => save.mutate(pending)}><Save className="size-4" /> Guardar</Button>
                <Button type="button" size="sm" variant="ghost" disabled={locked} onClick={() => setDraft(null)}><X className="size-4" /> Descartar</Button></> :
                <><input id={inputId} type="file" className="sr-only" accept={key === "exterior" ? "image/png" : "image/png,image/webp"} disabled={!canManage || !assets.isSuccess || locked || Boolean(draft) || (key === "exterior" && !background)}
                  onChange={(event) => { const file = event.target.files?.[0]; event.target.value = ""; if (file) upload.mutate({file, key, targetApp:app, revision:saved?.revision ?? 0}); }} />
                  <Button type="button" size="sm" variant="secondary" disabled={!canManage || !assets.isSuccess || locked || Boolean(draft) || (key === "exterior" && !background)} onClick={() => document.getElementById(inputId)?.click()}>
                    {locked ? <Loader2 className="size-4 animate-spin" /> : <Upload className="size-4" />} Cambiar
                  </Button></>}
            </div>
          </div>;
        })}
      </div>
      <p className="text-xs text-text-secondary">PNG o WEBP, máximo 2 MB. Icono exterior PNG de 1024 × 1024; el icono instalado de Android cambia con una nueva versión.</p>
    </SectionCard>
  );
}
