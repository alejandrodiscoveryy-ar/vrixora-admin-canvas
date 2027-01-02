import { useEffect, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useNavigate } from "@tanstack/react-router";
import { Activity, CreditCard, Eye, Loader2, ShieldCheck, Users, UserCheck, UserRoundX, KeyRound } from "lucide-react";
import { supabaseServices, type LicenseStatus, type ServiceClient } from "@/lib/services";
import { Badge } from "@/components/ui/badge";
import { Avatar, AvatarFallback, AvatarImage } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { toast } from "sonner";
import { useProjectPermissions } from "@/hooks/useProjects";
import { ModuleHeader } from "@/components/admin/ModuleHeader";
import { MetricCard } from "@/components/admin/MetricCard";
import { EmptyState } from "@/components/admin/EmptyState";
import { AdminDataTableShell } from "@/components/admin/AdminDataTableShell";
import { DataToolbar } from "@/components/admin/DataToolbar";
import { DetailList } from "@/components/admin/DetailList";
import { KpiGrid } from "@/components/admin/KpiGrid";
import { premiumSurface, premiumColumnHeaderSurface, premiumControlSurface, premiumInactiveBadge, premiumTableDensity, premiumTableRow } from "@/components/admin/density";
import { cn } from "@/lib/utils";
import { StatusBadge } from "@/components/admin/StatusBadge";
import { MobileActionsMenu } from "@/components/admin/MobileAdminSystem";
import { Card, CardContent } from "@/components/ui/card";
import type { AdminStatus } from "@/components/admin/types";
import { LicenseKeyDisplay } from "@/components/admin/LicenseKeyDisplay";
import { adoptionBadgeVariant, adoptionDotClass } from "@/lib/adoption-visual";

const statuses: { value: LicenseStatus; label: string }[] = [
  { value: "active", label: "Activa" },
  { value: "pending", label: "Pendiente" },
  { value: "expired", label: "Vencida" },
  { value: "suspended", label: "Suspendida" },
  { value: "revoked", label: "Revocada" },
];

function statusVisual(status: LicenseStatus | null): AdminStatus {
  if (!status) return "inactive";
  if (status === "active") return "active";
  if (status === "pending" || status === "suspended") return "pending";
  if (status === "expired" || status === "revoked") return "expired";
  return "inactive";
}

function statusLabel(status: LicenseStatus | null) {
  if (!status) return "Sin licencia";
  return statuses.find((item) => item.value === status)?.label ?? status;
}

function formatClientExpiry(value: string | null) {
  if (!value) return "Sin vencimiento";
  return new Intl.DateTimeFormat("es", { dateStyle: "medium" }).format(new Date(value));
}

export default function ClientesSection({ projectId }: { projectId: string }) {
  const [search, setSearch] = useState("");
  const [adoptionFilter, setAdoptionFilter] = useState("all");
  const [adoptionSort, setAdoptionSort] = useState("none");

  const query = useQuery({
    queryKey: ["admin-clients", projectId],
    queryFn: () => supabaseServices.licenses.listClients(projectId),
  });

  const allClients = useMemo(() => query.data ?? [], [query.data]);

  const clients = useMemo(() => {
    const filtered = allClients.filter((client) => {
      const matchesSearch =
        `${client.displayName} ${client.email} ${client.phone ?? ""}`
          .toLowerCase()
          .includes(search.toLowerCase());

      const matchesAdoption =
        adoptionFilter === "all" ||
        (client.adoptionLevel ?? "Sin actividad") === adoptionFilter;

      return matchesSearch && matchesAdoption;
    });

    if (adoptionSort === "high") {
      return [...filtered].sort(
        (left, right) => (right.adoptionScore ?? 0) - (left.adoptionScore ?? 0),
      );
    }

    if (adoptionSort === "low") {
      return [...filtered].sort(
        (left, right) => (left.adoptionScore ?? 0) - (right.adoptionScore ?? 0),
      );
    }

    return filtered;
  }, [allClients, search, adoptionFilter, adoptionSort]);

  const adoptionSummary = useMemo(
    () => ({
      high: allClients.filter((client) => client.adoptionLevel === "Alta").length,
      medium: allClients.filter((client) => client.adoptionLevel === "Media").length,
      inactive: allClients.filter(
        (client) => !client.adoptionLevel || client.adoptionLevel === "Sin actividad",
      ).length,
    }),
    [allClients],
  );

  if (query.isLoading) {
    return (
      <div className="flex items-center justify-center py-20">
        <Loader2 className="h-6 w-6 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <div className="min-w-0 space-y-3 md:space-y-4" data-admin-module="clientes" data-admin-reference="usuarios">
      <KpiGrid columns={4} density="compact">
        <MetricCard density="compact" appearance="premium"
          label="Total usuarios"
          value={allClients.length}
          description="Registrados en el sistema"
          icon={Users}
          module="clientes"
        />
        <MetricCard density="compact" appearance="premium"
          label="Adopción alta"
          value={adoptionSummary.high}
          description="Uso consolidado"
          icon={UserCheck}
          semanticState="success"
        />
        <MetricCard density="compact" appearance="premium"
          label="Adopción media"
          value={adoptionSummary.medium}
          description="Uso en desarrollo"
          icon={Activity}
          semanticState="warning"
        />
        <MetricCard density="compact" appearance="premium"
          label="Sin actividad"
          value={adoptionSummary.inactive}
          description="Sin actividad observable"
          icon={UserRoundX}
          semanticState="inactive"
        />
      </KpiGrid>

      <AdminDataTableShell density="compact" appearance="premium"
        title="Usuarios registrados"
        description="Registro y actividad de usuarios de la aplicación"
        actions={
          <DataToolbar density="compact" appearance="premium" embedded
            searchValue={search}
            onSearchChange={setSearch}
            searchPlaceholder="Nombre, correo o teléfono..."
            resultCount={clients.length}
            activeFilterCount={
              (search ? 1 : 0) +
              (adoptionFilter !== "all" ? 1 : 0) +
              (adoptionSort !== "none" ? 1 : 0)
            }
            filters={
              <>
                <Select value={adoptionFilter} onValueChange={setAdoptionFilter}>
                  <SelectTrigger aria-label="Filtrar por adopción" className={cn("w-full min-[420px]:w-[155px]", premiumControlSurface)}>
                    <SelectValue placeholder="Adopción" />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">Toda adopción</SelectItem>
                    <SelectItem value="Alta">Alta</SelectItem>
                    <SelectItem value="Media">Media</SelectItem>
                    <SelectItem value="Baja">Baja</SelectItem>
                    <SelectItem value="Sin actividad">Sin actividad</SelectItem>
                  </SelectContent>
                </Select>

                <Select value={adoptionSort} onValueChange={setAdoptionSort}>
                  <SelectTrigger aria-label="Ordenar por adopción" className={cn("w-full min-[420px]:w-[175px]", premiumControlSurface)}>
                    <SelectValue placeholder="Ordenar adopción" />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="none">Orden original</SelectItem>
                    <SelectItem value="high">Mayor adopción primero</SelectItem>
                    <SelectItem value="low">Menor adopción primero</SelectItem>
                  </SelectContent>
                </Select>
              </>
            }
            onReset={() => {
              setSearch("");
              setAdoptionFilter("all");
              setAdoptionSort("none");
            }}
          />
        }
        isEmpty={clients.length === 0}
        emptyState={
          <EmptyState density="compact"
            icon={Users}
            title="Sin usuarios encontrados"
            description="No hay usuarios que coincidan con los criterios actuales."
            module="clientes"
          />
        }
      >
        <div className="space-y-2 p-3 md:hidden">
          {clients.map((client) => (
            <Card
              key={client.userId}
              data-admin-module="clientes"
              className={cn("rounded-[var(--radius-card)]", premiumSurface, "shadow-[var(--shadow-xs)]")}
            >
              <CardContent className="space-y-2 p-3">
                <div className="flex min-w-0 items-center gap-2.5">
                  <Avatar className="h-9 w-9 shrink-0 border border-[var(--module-border)]">
                    <AvatarImage src={client.avatarUrl ?? undefined} />
                    <AvatarFallback className="bg-[var(--module-surface)] text-xs font-semibold text-[var(--module-foreground)]">
                      {client.displayName.slice(0, 2).toUpperCase()}
                    </AvatarFallback>
                  </Avatar>

                  <div className="min-w-0 flex-1">
                    <p className="text-sm font-semibold text-text-primary [overflow-wrap:anywhere]">
                      {client.displayName}
                    </p>
                    <p className="text-xs text-text-secondary [overflow-wrap:anywhere]">
                      {client.email}
                    </p>
                    <p className="text-xs text-text-secondary [overflow-wrap:anywhere]">
                      {client.phone || "Sin teléfono"}
                    </p>
                  </div>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <Badge
                    variant={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad")}
                    className={cn("gap-1.5 rounded-full", adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" && premiumInactiveBadge)}
                    style={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" ? { color: "var(--text-secondary)" } : undefined}
                  >
                    <span
                      aria-hidden="true"
                      className={`h-2 w-2 shrink-0 rounded-full ${adoptionDotClass(
                        client.adoptionLevel ?? "Sin actividad",
                      )}`}
                    />
                    {client.adoptionLevel ?? "Sin actividad"} · {client.adoptionScore ?? 0}
                  </Badge>

                  <Badge variant="secondary">
                    {client.usageProfile ?? "Sin actividad"}
                  </Badge>
                </div>
              </CardContent>
            </Card>
          ))}
        </div>

        <div className="hidden min-w-0 overflow-hidden md:block md:overflow-x-auto">
          <Table className={premiumTableDensity}>
            <TableHeader className={premiumColumnHeaderSurface}>
              <TableRow>
                <TableHead>Cliente</TableHead>
                <TableHead>Contacto</TableHead>
                <TableHead>Adopción</TableHead>
                <TableHead>Perfil de uso</TableHead>
              </TableRow>
            </TableHeader>

            <TableBody>
              {clients.map((client) => (
                <TableRow
                  key={client.userId}
                  className={cn("group", premiumTableRow)}
                >
                  <TableCell>
                    <div className="flex min-w-0 items-center gap-2.5">
                      <Avatar className="h-8 w-8 shrink-0 border border-border-default">
                        <AvatarImage src={client.avatarUrl ?? undefined} />
                        <AvatarFallback className="bg-[var(--module-surface)] text-xs font-semibold text-[var(--module-foreground)]">
                          {client.displayName.slice(0, 2).toUpperCase()}
                        </AvatarFallback>
                      </Avatar>

                      <div className="min-w-0">
                        <p className="truncate text-sm font-semibold text-foreground">
                          {client.displayName}
                        </p>
                        <p className="truncate text-xs text-text-secondary">
                          {client.email}
                        </p>
                      </div>
                    </div>
                  </TableCell>

                  <TableCell className="text-xs text-text-secondary">
                    {client.phone || "Sin teléfono"}
                  </TableCell>

                  <TableCell>
                    <Badge
                      variant={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad")}
                      className={cn("gap-1.5 rounded-full", adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" && premiumInactiveBadge)}
                    style={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" ? { color: "var(--text-secondary)" } : undefined}
                    >
                      <span
                        aria-hidden="true"
                      className={`h-2 w-2 shrink-0 rounded-full ${adoptionDotClass(
                          client.adoptionLevel ?? "Sin actividad",
                        )}`}
                      />
                      {client.adoptionLevel ?? "Sin actividad"} · {client.adoptionScore ?? 0}
                    </Badge>
                  </TableCell>

                  <TableCell className="text-xs text-text-secondary">
                    {client.usageProfile ?? "Sin actividad"}
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </div>
      </AdminDataTableShell>
    </div>
  );
}
export function LegacyClientesSection({ projectId }: { projectId: string }) {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const [search, setSearch] = useState("");
  const [adoptionFilter, setAdoptionFilter] = useState("all");
  const [adoptionSort, setAdoptionSort] = useState("none");
  const [selected, setSelected] = useState<ServiceClient | null>(null);

  const query = useQuery({
    queryKey: ["admin-clients", projectId],
    queryFn: () => supabaseServices.licenses.listClients(projectId),
  });
  const { data: permissions = [] } = useProjectPermissions(projectId);
  const canManage =
    permissions.includes("customers.manage") && permissions.includes("licenses.manage");

  const licenses = useQuery({
    queryKey: ["admin-licenses", projectId],
    queryFn: () => supabaseServices.licenses.list(projectId),
  });
  const plans = useQuery({
    queryKey: ["admin-license-plans", projectId],
    queryFn: () => supabaseServices.licenses.listAdminPlans(projectId),
  });

  const allClients = useMemo(() => query.data ?? [], [query.data]);
  const licenseById = useMemo(
    () => new Map((licenses.data ?? []).map((license) => [license.id, license])),
    [licenses.data],
  );
  const planByCode = useMemo(
    () => new Map((plans.data ?? []).map((plan) => [plan.code.toLowerCase(), plan])),
    [plans.data],
  );

  const clients = useMemo(() => {
    const filtered = allClients.filter((client) => {
      const matchesSearch =
        `${client.displayName} ${client.email} ${client.phone ?? ""} ${client.licenseKey ?? ""} ${client.plan}`
          .toLowerCase()
          .includes(search.toLowerCase());

      const matchesAdoption =
        adoptionFilter === "all" ||
        (client.adoptionLevel ?? "Sin actividad") === adoptionFilter;

      return matchesSearch && matchesAdoption;
    });

    if (adoptionSort === "high") {
      return [...filtered].sort(
        (left, right) => (right.adoptionScore ?? 0) - (left.adoptionScore ?? 0),
      );
    }

    if (adoptionSort === "low") {
      return [...filtered].sort(
        (left, right) => (left.adoptionScore ?? 0) - (right.adoptionScore ?? 0),
      );
    }

    return filtered;
  }, [allClients, search, adoptionFilter, adoptionSort]);

  const { activeClients, trialClients, expiringSoon } = useMemo(() => {
    const now = Date.now();
    const sevenDaysFromNow = now + 7 * 86_400_000;

    const hasActiveLicense = (client: ServiceClient) => {
      if (!client.licenseId || client.status !== "active") return false;
      const license = licenseById.get(client.licenseId);
      const expiresAt = license?.expiresAt ?? client.expiresAt;
      return !expiresAt || new Date(expiresAt).getTime() >= now;
    };

    const isTrialLicense = (client: ServiceClient) => {
      if (!hasActiveLicense(client)) return false;
      const license = client.licenseId ? licenseById.get(client.licenseId) : undefined;
      const planCode = (license?.plan ?? client.plan ?? "").toLowerCase();
      const plan = planByCode.get(planCode);
      return (
        planCode === "trial" ||
        license?.licenseType.toLowerCase() === "trial" ||
        plan?.licenseType.toLowerCase() === "trial"
      );
    };

    return {
      activeClients: allClients.filter(hasActiveLicense).length,
      trialClients: allClients.filter(isTrialLicense).length,
      expiringSoon: allClients.filter((client) => {
        if (!hasActiveLicense(client) || !client.licenseId) return false;
        const license = licenseById.get(client.licenseId);
        const expiresAt = license?.expiresAt ?? client.expiresAt;
        if (!expiresAt) return false;
        const expiration = new Date(expiresAt).getTime();
        return expiration >= now && expiration <= sevenDaysFromNow;
      }).length,
    };
  }, [allClients, licenseById, planByCode]);

  const updateStatusMutation = useMutation({
    mutationFn: ({
      userId,
      status,
      reason,
    }: {
      userId: string;
      status: LicenseStatus;
      reason: string;
    }) => supabaseServices.licenses.setClientStatus(projectId, userId, status, reason),
    onSuccess: () => {
      toast.success("Estado del cliente actualizado");
      setSelected(null);
      void queryClient.invalidateQueries({ queryKey: ["admin-clients", projectId] });
      void queryClient.invalidateQueries({ queryKey: ["admin-licenses", projectId] });
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : String(error)),
  });

  if (query.isLoading) {
    return (
      <div className="flex items-center justify-center py-20">
        <Loader2 className="h-6 w-6 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <div className="min-w-0 space-y-3 md:space-y-4" data-admin-module="clientes" data-admin-reference="usuarios">
      <ModuleHeader density="compact"
        title="Usuarios app"
        description="Directorio de clientes, usuarios registrados y estado de sus licencias."
        icon={Users}
        module="clientes"
      />

      <KpiGrid columns={4} density="compact">
        <MetricCard density="compact" appearance="premium"
          label="Total usuarios"
          value={allClients.length}
          description="Registrados en sistema"
          icon={Users}
          module="clientes"
        />
        <MetricCard density="compact" appearance="premium"
          label="Activos"
          value={activeClients}
          description="Con licencia vigente"
          icon={ShieldCheck}
          semanticState="success"
        />
        <MetricCard density="compact" appearance="premium"
          label="En prueba"
          value={trialClients}
          description="Plan trial activo"
          icon={KeyRound}
          module="clientes"
        />
        <MetricCard density="compact" appearance="premium"
          label="Vencen en 7 días"
          value={expiringSoon}
          description="Requieren renovación"
          icon={CreditCard}
          semanticState="warning"
        />
      </KpiGrid>

      {/* Tabla con FilterToolbar & AdminDataTableShell */}
      <AdminDataTableShell density="compact" appearance="premium"
        title="Usuarios registrados"
        description="Gestión detallada de cuentas y accesos"
        actions={
          <DataToolbar density="compact" appearance="premium" embedded
            searchValue={search}
            onSearchChange={setSearch}
            searchPlaceholder="Nombre, correo, teléfono o licencia..."
            resultCount={clients.length}
            activeFilterCount={
              (search ? 1 : 0) +
              (adoptionFilter !== "all" ? 1 : 0) +
              (adoptionSort !== "none" ? 1 : 0)
            }
            filters={
              <>
                <Select value={adoptionFilter} onValueChange={setAdoptionFilter}>
                  <SelectTrigger aria-label="Filtrar por adopción" className={cn("w-full min-[420px]:w-[155px]", premiumControlSurface)}>
                    <SelectValue placeholder="Adopción" />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">Toda adopción</SelectItem>
                    <SelectItem value="Alta">Alta</SelectItem>
                    <SelectItem value="Media">Media</SelectItem>
                    <SelectItem value="Baja">Baja</SelectItem>
                    <SelectItem value="Sin actividad">Sin actividad</SelectItem>
                  </SelectContent>
                </Select>

                <Select value={adoptionSort} onValueChange={setAdoptionSort}>
                  <SelectTrigger aria-label="Ordenar por adopción" className={cn("w-full min-[420px]:w-[175px]", premiumControlSurface)}>
                    <SelectValue placeholder="Ordenar adopción" />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="none">Orden original</SelectItem>
                    <SelectItem value="high">Mayor adopción primero</SelectItem>
                    <SelectItem value="low">Menor adopción primero</SelectItem>
                  </SelectContent>
                </Select>
              </>
            }
            onReset={() => {
              setSearch("");
              setAdoptionFilter("all");
              setAdoptionSort("none");
            }}
          />
        }
        isEmpty={clients.length === 0}
        emptyState={
          <EmptyState density="compact"
            icon={Users}
            title="Sin usuarios encontrados"
            description="No hay clientes que coincidan con los criterios de búsqueda actuales."
            module="clientes"
          />
        }
      >
        <div className="space-y-2 p-3 md:hidden">
          {clients.map((client) => (
            <Card
              key={client.userId}
              data-admin-module="clientes"
              className={cn("rounded-[var(--radius-card)]", premiumSurface, "shadow-[var(--shadow-xs)]")}
            >
              <CardContent className="space-y-2 p-3">
                <div className="flex min-w-0 items-center gap-2.5">
                  <Avatar className="h-9 w-9 shrink-0 border border-[var(--module-border)]">
                    <AvatarImage src={client.avatarUrl ?? undefined} />
                    <AvatarFallback className="bg-[var(--module-surface)] text-xs font-semibold text-[var(--module-foreground)]">
                      {client.displayName.slice(0, 2).toUpperCase()}
                    </AvatarFallback>
                  </Avatar>
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-semibold text-text-primary">
                      {client.displayName}
                    </p>
                    <p className="truncate text-xs text-text-secondary">{client.email}</p>
                  </div>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <Badge variant="info" className="rounded-full capitalize">
                    {client.plan ?? "Sin licencia"}
                  </Badge>
                  <StatusBadge
                    status={statusVisual(client.status)}
                    label={statusLabel(client.status)}
                  />
                  <Badge
                    variant={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad")}
                    className={cn("gap-1.5 rounded-full", adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" && premiumInactiveBadge)}
                    style={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" ? { color: "var(--text-secondary)" } : undefined}
                  >
                    <span
                      aria-hidden="true"
                      className={`h-2 w-2 shrink-0 rounded-full ${adoptionDotClass(
                        client.adoptionLevel ?? "Sin actividad",
                      )}`}
                    />
                    {client.adoptionLevel ?? "Sin actividad"} · {client.adoptionScore ?? 0}
                  </Badge>
                </div>

                <DetailList
                  className="gap-y-2 [&>div]:flex [&>div]:items-center [&>div]:justify-between [&>div]:gap-3 [&>div]:pb-2 [&_dd]:mt-0 [&_dd]:text-right [&_dt]:text-xs"
                  items={[
                    {
                      label: "Vence",
                      value: formatClientExpiry(client.expiresAt),
                    },
                    {
                      label: "Licencia",
                      value: <LicenseKeyDisplay value={client.licenseKey} />,
                    },
                  ]}
                />

                <div className="flex items-center justify-end gap-2 pt-1">
                  <Button
                    size="sm"
                    variant="ghost"
                    className="min-h-11"
                    onClick={() =>
                      void navigate({
                        to: "/admin/proyectos/$id/clientes/$clientId",
                        params: { id: projectId, clientId: client.userId },
                      })
                    }
                  >
                    <Eye className="h-4 w-4" /> Ver ficha
                  </Button>
                  {canManage && client.licenseId ? (
                    <MobileActionsMenu
                      items={[{ label: "Gestionar", onSelect: () => setSelected(client) }]}
                    />
                  ) : null}
                </div>
              </CardContent>
            </Card>
          ))}
        </div>

        <div className="hidden min-w-0 overflow-hidden md:block md:overflow-x-auto">
          <Table className={premiumTableDensity}>
            <TableHeader className={premiumColumnHeaderSurface}>
              <TableRow>
                <TableHead>Cliente</TableHead>
                <TableHead>Contacto</TableHead>
                <TableHead>Licencia / Plan</TableHead>
                <TableHead>Estado</TableHead>
                <TableHead>Adopción</TableHead>
                <TableHead>Vencimiento</TableHead>
                <TableHead className="text-right">Acciones</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {clients.map((client) => {
                const expiresAt = client.expiresAt
                  ? new Date(client.expiresAt).getTime()
                  : Number.NaN;
                const diffDays = Math.ceil((expiresAt - Date.now()) / 86_400_000);
                const isExpiring = diffDays >= 0 && diffDays <= 7;

                return (
                  <TableRow
                    key={client.userId}
                    className={cn("group", premiumTableRow)}
                  >
                    <TableCell>
                      <div className="flex min-w-0 items-center gap-2.5">
                        <Avatar className="h-8 w-8 shrink-0 border border-border-default">
                          <AvatarImage src={client.avatarUrl ?? undefined} />
                          <AvatarFallback className="bg-[var(--module-surface)] text-xs font-semibold text-[var(--module-foreground)]">
                            {client.displayName.slice(0, 2).toUpperCase()}
                          </AvatarFallback>
                        </Avatar>
                        <div className="min-w-0">
                          <p className="font-semibold text-foreground text-sm truncate">
                            {client.displayName}
                          </p>
                          <p className="truncate text-xs text-text-secondary">{client.email}</p>
                        </div>
                      </div>
                    </TableCell>
                    <TableCell className="text-xs text-text-secondary">
                      <div>{client.phone || "Sin teléfono"}</div>
                    </TableCell>
                    <TableCell>
                      <div className="space-y-1">
                        <Badge
                          variant="info"
                          className="rounded-full text-xs capitalize font-medium"
                        >
                          {client.plan ?? "Sin licencia"}
                        </Badge>
                        <LicenseKeyDisplay value={client.licenseKey} />
                      </div>
                    </TableCell>
                    <TableCell>
                      <StatusBadge
                        status={statusVisual(client.status)}
                        label={statusLabel(client.status)}
                      />
                    </TableCell>
                    <TableCell>
                      <div className="min-w-[110px]">
                        <Badge
                          variant={adoptionBadgeVariant(
                            client.adoptionLevel ?? "Sin actividad",
                          )}
                          className={cn("gap-1.5 rounded-full", adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" && premiumInactiveBadge)}
                    style={adoptionBadgeVariant(client.adoptionLevel ?? "Sin actividad") === "inactive" ? { color: "var(--text-secondary)" } : undefined}
                        >
                          <span
                            aria-hidden="true"
                      className={`h-2 w-2 shrink-0 rounded-full ${adoptionDotClass(
                              client.adoptionLevel ?? "Sin actividad",
                            )}`}
                          />
                          {client.adoptionLevel ?? "Sin actividad"} · {client.adoptionScore ?? 0}
                        </Badge>
                        <p className="mt-1 text-[11px] text-muted-foreground">
                          {client.usageProfile ?? "Sin actividad"}
                        </p>
                      </div>
                    </TableCell>
                    <TableCell className="text-xs">
                      <span
                        className={
                          isExpiring ? "text-amber-400 font-semibold" : "text-muted-foreground"
                        }
                      >
                        {formatClientExpiry(client.expiresAt)}
                      </span>
                    </TableCell>
                    <TableCell className="text-right">
                      <div className="flex items-center justify-end gap-1.5">
                        <Button
                          variant="ghost"
                          size="sm"
                          className="h-8 text-xs"
                          onClick={() =>
                            void navigate({
                              to: "/admin/proyectos/$id/clientes/$clientId",
                              params: { id: projectId, clientId: client.userId },
                            })
                          }
                        >
                          <Eye className="h-3.5 w-3.5" />
                          Ver ficha
                        </Button>
                        {canManage && client.licenseId && (
                          <MobileActionsMenu
                            items={[{ label: "Gestionar", onSelect: () => setSelected(client) }]}
                          />
                        )}
                      </div>
                    </TableCell>
                  </TableRow>
                );
              })}
            </TableBody>
          </Table>
        </div>
      </AdminDataTableShell>

      {/* Client management remains available; billing starts in Cliente 360. */}
      <ClientManageDialog
        client={selected}
        onClose={() => setSelected(null)}
        onSave={(status, reason) => {
          if (!selected) return;
          updateStatusMutation.mutate({ userId: selected.userId, status, reason });
        }}
        isPending={updateStatusMutation.isPending}
      />
    </div>
  );
}

function ClientManageDialog({
  client,
  onClose,
  onSave,
  isPending,
}: {
  client: ServiceClient | null;
  onClose: () => void;
  onSave: (status: LicenseStatus, reason: string) => void;
  isPending: boolean;
}) {
  const [status, setStatus] = useState<LicenseStatus>("active");
  const [reason, setReason] = useState("");

  useEffect(() => {
    if (client) {
      if (client.status) setStatus(client.status);
      setReason("");
    }
  }, [client]);

  if (!client) return null;

  const requiresReason = status === "suspended" || status === "revoked";

  return (
    <Dialog open={Boolean(client)} onOpenChange={onClose}>
      <DialogContent className="max-w-md">
        <DialogHeader>
          <DialogTitle>Gestionar cliente: {client.displayName}</DialogTitle>
          <DialogDescription>
            Actualiza el estado de la licencia y cuenta asociada.
          </DialogDescription>
        </DialogHeader>
        <div className="grid gap-4 py-2">
          <div className="grid gap-2">
            <Label>Estado de la licencia</Label>
            <Select value={status} onValueChange={(v) => setStatus(v as LicenseStatus)}>
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {statuses.map((s) => (
                  <SelectItem key={s.value} value={s.value}>
                    {s.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          {requiresReason && (
            <div className="grid gap-2">
              <Label>Motivo (requerido)</Label>
              <Textarea
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                placeholder="Indica el motivo de la suspensión o revocación..."
              />
            </div>
          )}
        </div>
        <DialogFooter>
          <Button variant="outline" onClick={onClose}>
            Cancelar
          </Button>
          <Button
            onClick={() => onSave(status, reason)}
            disabled={isPending || (requiresReason && !reason.trim())}
          >
            Guardar cambios
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
