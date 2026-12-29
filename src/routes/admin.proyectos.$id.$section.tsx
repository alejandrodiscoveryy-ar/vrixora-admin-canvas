import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { lazy, Suspense, useEffect, type ReactNode } from "react";
import { ShieldX } from "lucide-react";

import { useSupabaseAuth } from "@/lib/supabase-auth";
import { useProject, useProjectPermissions } from "@/hooks/useProjects";
import type { ProjectPermission } from "@/lib/services";

const TuktukLabelDirectory = lazy(() => import("@/features/admin/TuktukLabelDirectory"));
const TuktukManualSection = lazy(() => import("@/features/admin/TuktukManualSection"));
const SystemHealthSection = lazy(() => import("@/features/admin/SystemHealthSection"));
const GeneralSummary = lazy(() => import("./admin.proyectos.$id.index").then(m => ({ default: m.ResumenPage })));
const ClientesSection = lazy(() => import("@/features/admin/ClientesSection"));
const LicenciasSection = lazy(() => import("@/features/admin/LicenciasSection"));
const PagosSection = lazy(() => import("@/features/admin/PagosSection"));
const EmpleadosSection = lazy(() => import("@/features/admin/EmpleadosSection"));
const RendimientoSection = lazy(() => import("@/features/admin/RendimientoSection"));
const ConfiguracionSection = lazy(() => import("@/features/admin/ConfiguracionSection"));
const ComunicadosSection = lazy(() => import("@/features/admin/ComunicadosSection"));
const IntegracionesSection = lazy(() => import("@/features/admin/IntegracionesSection"));
const PlanesPreciosSection = lazy(() => import("@/features/admin/PlanesPreciosSection"));
const AuditoriaSection = lazy(() => import("@/features/admin/AuditoriaSection"));
const ComercialSection = lazy(() => import("@/features/admin/ComercialSection"));
const EmpresasPilotSection = lazy(() => import("@/features/admin/EmpresasPilotSection"));
const MarketplaceSection = lazy(() => import("@/features/admin/MarketplaceSection"));
const AdministrationWorkspace = lazy(() => import("@/features/admin/AdministrationWorkspace"));

import { Card, CardContent } from "@/components/ui/card";

const SECTION_PERMISSION: Record<string, ProjectPermission> = {
  empresas: "settings.manage",
  etiquetas: "settings.manage",
  salud: "settings.manage",
  "manual-procedimientos": "settings.manage",
  "panel-general": "project.view",
  clientes: "customers.view",
  comercial: "commercial.view",
  licencias: "licenses.view",
  planes: "plans.view",
  pagos: "payments.view",
  empleados: "members.view",
  rendimiento: "analytics.view",
  configuracion: "settings.view",
  comunicados: "settings.view",
  integraciones: "settings.view",
  auditoria: "audit.view",
  trabajos: "marketplace.view",
};

export const Route = createFileRoute("/admin/proyectos/$id/$section")({
  component: SectionPage,
});

function SectionPage() {
  const { id, section } = Route.useParams();
  const { user, loading } = useSupabaseAuth();
  const navigate = useNavigate();

  const { data: project, isLoading: projectLoading } =
    useProject(id);

  const {
    data: permissions = [],
    isLoading: permissionsLoading,
  } = useProjectPermissions(id);

  const requiredPermission = SECTION_PERMISSION[section];

  useEffect(() => {
    if (!loading && !user) {
      navigate({ to: "/admin/login" });
    }
  }, [user, loading, navigate]);

  if (
    loading ||
    projectLoading ||
    permissionsLoading ||
    !user ||
    !project
  ) {
    return null;
  }

  if (
    requiredPermission &&
    !permissions.includes(requiredPermission)
  ) {
    return (
      <Card className="border-destructive/30 bg-destructive/5">
        <CardContent className="flex flex-col items-center gap-3 py-12 text-center">
          <ShieldX className="h-10 w-10 text-destructive" />

          <div>
            <h2 className="font-semibold">Acceso denegado</h2>

            <p className="mt-1 text-sm text-muted-foreground">
              Tu rol no tiene permiso para acceder a esta sección.
            </p>
          </div>
        </CardContent>
      </Card>
    );
  }

  const renderAdministration = (content: ReactNode) =>
    project.slug === "tuktuk-control" ? (
      <AdministrationWorkspace projectId={id} activeSection={section} permissions={permissions}>
        {content}
      </AdministrationWorkspace>
    ) : (
      content
    );

  const content = (() => {
    switch (section) {
    case "empresas":
      return project.slug === "tuktuk-control" ? <EmpresasPilotSection projectId={id} /> : <div>Sección no disponible.</div>;
    case "etiquetas":
      return project.slug === "tuktuk-control" ? <TuktukLabelDirectory projectId={id} /> : <div>Sección no disponible.</div>;
    case "manual-procedimientos":
      return project.slug === "tuktuk-control" ? <TuktukManualSection projectId={id} /> : <div>Sección no disponible.</div>;
    case "salud":
      return project.slug === "tuktuk-control" ? <SystemHealthSection /> : null;
    case "panel-general":
      return <GeneralSummary id={id} />;

    case "clientes":
      return <ClientesSection projectId={id} />;

    case "comercial":
      return <ComercialSection projectId={id} />;

    case "licencias":
      return <LicenciasSection projectId={id} />;

    case "pagos":
      return <PagosSection projectId={id} />;

    case "planes":
      return <PlanesPreciosSection projectId={id} />;

    case "empleados":
      return renderAdministration(<EmpleadosSection projectId={id} premium={project.slug === "tuktuk-control"} />);

    case "rendimiento":
      return <RendimientoSection projectId={id} />;

    case "configuracion":
      return renderAdministration(<ConfiguracionSection projectId={id} />);

    case "comunicados":
      return renderAdministration(<ComunicadosSection projectId={id} premium={project.slug === "tuktuk-control"} />);

    case "integraciones":
      return renderAdministration(<IntegracionesSection projectId={id} premium={project.slug === "tuktuk-control"} />);

    case "auditoria":
      return <AuditoriaSection projectId={id} />;

    case "trabajos":
      return <MarketplaceSection projectId={id} welcomeDrivers={project.slug === "tuktuk-control"} />;

    default:
      return (
        <div className="text-sm text-muted-foreground">
          Sección no encontrada.
        </div>
      );
    }
  })();

  return (
    <Suspense
      fallback={
        <div role="status" className="flex min-h-44 w-full items-center justify-center rounded-2xl border border-border/60 bg-background/45 px-4 py-8 text-sm text-muted-foreground">
          Cargando módulo…
        </div>
      }
    >
      {content}
    </Suspense>
  );
}
