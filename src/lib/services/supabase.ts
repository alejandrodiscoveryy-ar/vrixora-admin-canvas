import type { Employee, HistoryEntry, Project } from "@/lib/mock-data";
import { getSupabaseClient } from "@/lib/supabase";
import type {
  AdminServices,
  Currency,
  LicensePlan,
  LicenseStatus,
  LicenseType,
  LicenseValidationResult,
  ServiceLicense,
  ServiceClient,
  ServicePayment,
  CreateLicenseInput,
  LicenseAuditEntry,
  LicenseDevice,
  LicenseBillingInput,
  ProjectPermission,
  UsageAnalyticsDay,
  RetentionMetrics,
  BillingPreview,
  BillingReceipt,
  PaymentCancellationPreview,
  WhatsAppSettings,
  CommercialLead,
  CommercialCampaign,
  CommercialLeadHistoryEntry,
  BusinessAuditEvent,
  P0ASettings,
  MarketplaceReferralRewardSettings,
  ExchangeRateHistoryEntry,
  Preinvoice,
  Client360,
  Client360Payment,
  Client360Preinvoice,
  Client360ReferralPerson,
  ReferralCampaign,
  MobileAnnouncementResult,
  MobilePushAudience,
  MarketplaceOverview,
  MarketplaceDriver,
  MarketplaceDriver360,
  MarketplaceDriverFinancial360,
  MarketplaceDriverRecordPage,
  MarketplaceJob,
  MarketplaceJobDetail,
  MarketplaceCustomer,
  MarketplaceCustomer360,
  MarketplaceCustomerHistoryItem,
  MarketplaceTopup,
  MarketplaceWallet,
  MarketplaceFinancialSettings,
  MarketplaceCommercialSettings,
  MarketplaceDispatchSettings,
  MarketplaceTestMode,
  MarketplaceIncident,
  MarketplaceIncidentResolution,
} from "./types";
import { requireOnline } from "@/lib/pwa";
import { generateProjectIconVariants } from "@/lib/project-icon-variants";

function throwIfError(error: { message: string } | null) {
  if (error) throw new Error(error.message);
}

function mapClient360(data: Record<string, unknown>): Client360 {
  const client = data.client as Record<string, unknown>;
  const permissions = data.permissions as Record<string, unknown>;
  const license = data.license as Record<string, unknown> | null;
  const lastPayment = data.last_payment as Record<string, unknown> | null;
  const commercial = data.commercial as Record<string, unknown> | null;
  const billing = data.billing as Record<string, unknown> | null;
  const referrals = data.referrals as Record<string, unknown> | null;
  const adoption = (data.adoption ?? {}) as Record<string, unknown>;
  const adoptionBreakdown = (adoption.breakdown ?? {}) as Record<string, unknown>;
  const mapPayment = (row: Record<string, unknown>): Client360Payment => ({
    id: String(row.id),
    licenseId: row.license_id ? String(row.license_id) : null,
    preinvoiceId: row.preinvoice_id ? String(row.preinvoice_id) : null,
    plan: String(row.plan),
    planName: String(row.plan_name ?? row.plan),
    amount: Number(row.amount),
    currency: row.currency as Client360Payment["currency"],
    method: row.method as Client360Payment["method"],
    reference: String(row.reference),
    status: row.status as Client360Payment["status"],
    notes: row.notes ? String(row.notes) : null,
    chargedAt: String(row.charged_at),
    createdAt: String(row.created_at),
    receiptId: row.receipt_id ? String(row.receipt_id) : null,
    receiptNumber: row.receipt_number ? String(row.receipt_number) : null,
    isTest: Boolean(row.is_test),
  });
  const mapReferral = (row: Record<string, unknown>): Client360ReferralPerson => ({
    relationshipId: String(row.relationship_id),
    userId: String(row.user_id),
    name: String(row.name),
    email: row.email ? String(row.email) : undefined,
    referralCode: row.referral_code ? String(row.referral_code) : null,
    createdAt: String(row.created_at),
    isTest: Boolean(row.is_test),
    rewardStatus: row.reward_status as Client360ReferralPerson["rewardStatus"],
    rewardDays: row.reward_days == null ? null : Number(row.reward_days),
  });
  return {
    permissions: {
      licenses: Boolean(permissions.licenses),
      payments: Boolean(permissions.payments),
      commercial: Boolean(permissions.commercial),
      audit: Boolean(permissions.audit),
    },
    client: {
      id: String(client.id),
      email: String(client.email),
      displayName: String(client.display_name ?? client.email),
      phone: client.phone ? String(client.phone) : null,
      avatarUrl: client.avatar_url ? String(client.avatar_url) : null,
      registeredAt: String(client.registered_at),
    },
    license: license
      ? {
          id: String(license.id),
          licenseKey: String(license.license_key),
          licenseType: String(license.license_type),
          planCode: String(license.plan_code),
          planName: String(license.plan_name),
          status: license.status as LicenseStatus,
          activatedAt: license.activated_at ? String(license.activated_at) : null,
          expiresAt: license.expires_at ? String(license.expires_at) : null,
          lastRenewedAt: license.last_renewed_at ? String(license.last_renewed_at) : null,
          maxDevices: Number(license.max_devices),
          activeDevices: Number(license.active_devices),
          devices: ((license.devices ?? []) as Array<Record<string, unknown>>).map((device) => ({
            id: String(device.id),
            label: device.label ? String(device.label) : null,
            firstSeenAt: String(device.first_seen_at),
            lastSeenAt: String(device.last_seen_at),
            revokedAt: device.revoked_at ? String(device.revoked_at) : null,
          })),
        }
      : null,
    lastPayment: lastPayment
      ? {
          id: String(lastPayment.id),
          amount: Number(lastPayment.amount),
          currency: lastPayment.currency as Client360Payment["currency"],
          status: lastPayment.status as Client360Payment["status"],
          chargedAt: String(lastPayment.charged_at),
          plan: String(lastPayment.plan),
          planName: String(lastPayment.plan_name ?? lastPayment.plan),
        }
      : null,
    commercial: commercial
      ? {
          id: String(commercial.id),
          source: commercial.source as NonNullable<Client360["commercial"]>["source"],
          medium: commercial.medium ? String(commercial.medium) : null,
          campaign: commercial.campaign ? String(commercial.campaign) : null,
          referralCode: commercial.referral_code ? String(commercial.referral_code) : null,
          referredById: commercial.referred_by_id ? String(commercial.referred_by_id) : null,
          referredByName: commercial.referred_by_name ? String(commercial.referred_by_name) : null,
          status: commercial.status as NonNullable<Client360["commercial"]>["status"],
          responsibleId: commercial.responsible_id ? String(commercial.responsible_id) : null,
          responsibleName: commercial.responsible_name ? String(commercial.responsible_name) : null,
          notes: commercial.notes ? String(commercial.notes) : null,
          lastInteractionAt: commercial.last_interaction_at
            ? String(commercial.last_interaction_at)
            : null,
          nextActionAt: commercial.next_action_at ? String(commercial.next_action_at) : null,
        }
      : null,
    billing: billing
      ? {
          preinvoices: ((billing.preinvoices ?? []) as Array<Record<string, unknown>>).map(
            (row): Client360Preinvoice => ({
              id: String(row.id),
              number: Number(row.number),
              planCode: String(row.plan_code),
              planName: String(row.plan_name),
              chargeAmount: Number(row.charge_amount),
              chargeCurrency: row.charge_currency as Client360Preinvoice["chargeCurrency"],
              status: row.status as Client360Preinvoice["status"],
              isTest: Boolean(row.is_test),
              issuedAt: String(row.issued_at),
              expiresAt: String(row.expires_at),
              paidPaymentId: row.paid_payment_id ? String(row.paid_payment_id) : null,
            }),
          ),
          payments: ((billing.payments ?? []) as Array<Record<string, unknown>>).map(mapPayment),
          receipts: ((billing.receipts ?? []) as Array<Record<string, unknown>>).map((row) => ({
            id: String(row.id),
            paymentId: String(row.payment_id),
            receiptNumber: String(row.receipt_number),
            createdAt: String(row.created_at),
            isTest: Boolean(row.is_test),
          })),
        }
      : null,
    referrals: referrals
      ? {
          rewardDays: Number(referrals.reward_days ?? 15),
          referredBy: referrals.referred_by
            ? mapReferral(referrals.referred_by as Record<string, unknown>)
            : null,
          referredClients: (
            (referrals.referred_clients ?? []) as Array<Record<string, unknown>>
          ).map(mapReferral),
        }
      : null,
    adoption: {
      score: Number(adoption.score ?? 0),
      level: String(adoption.level ?? "Sin actividad") as Client360["adoption"]["level"],
      usageProfile: String(
        adoption.usage_profile ?? "Sin actividad",
      ) as Client360["adoption"]["usageProfile"],
      lastActivityAt: adoption.last_activity_at ? String(adoption.last_activity_at) : null,
      daysSinceActivity:
        adoption.days_since_activity == null ? null : Number(adoption.days_since_activity),
      activeDays30: Number(adoption.active_days_30 ?? 0),
      records30: Number(adoption.records_30 ?? 0),
      activeWeeks30: Number(adoption.active_weeks_30 ?? 0),
      entityTypes30: Number(adoption.entity_types_30 ?? 0),
      breakdown: {
        frequency: Number(adoptionBreakdown.frequency ?? 0),
        recency: Number(adoptionBreakdown.recency ?? 0),
        consistency: Number(adoptionBreakdown.consistency ?? 0),
        depth: Number(adoptionBreakdown.depth ?? 0),
      },
    },
    activity: ((data.activity ?? []) as Array<Record<string, unknown>>).map((row) => ({
      id: String(row.id),
      type: row.type as Client360["activity"][number]["type"],
      title: String(row.title),
      description: row.description ? String(row.description) : null,
      occurredAt: String(row.occurred_at),
    })),
  };
}

function mapBillingPreview(data: Record<string, unknown>): BillingPreview {
  return {
    licenseId: data.license_id ? String(data.license_id) : null,
    previousPlan: String(data.previous_plan),
    newPlan: String(data.new_plan),
    licenseType: String(data.license_type),
    previousExpiresAt: data.previous_expires_at ? String(data.previous_expires_at) : null,
    newStartedAt: String(data.new_started_at),
    newExpiresAt: data.new_expires_at ? String(data.new_expires_at) : null,
    durationDays: data.duration_days == null ? null : Number(data.duration_days),
    maxDevices: Number(data.max_devices),
    price: Number(data.price),
    currency: data.currency as BillingPreview["currency"],
    applicationRule: data.application_rule as BillingPreview["applicationRule"],
    isTrialConversion: Boolean(data.is_trial_conversion),
  };
}

function mapPaymentCancellationPreview(data: Record<string, unknown>): PaymentCancellationPreview {
  return {
    paymentId: String(data.payment_id),
    status: data.status as PaymentCancellationPreview["status"],
    clientName: String(data.client_name ?? "Cliente"),
    clientEmail: String(data.client_email ?? ""),
    amount: Number(data.amount),
    currency: data.currency as PaymentCancellationPreview["currency"],
    planName: String(data.plan_name ?? "Plan"),
    preinvoiceNumber: data.preinvoice_number == null ? null : Number(data.preinvoice_number),
    receiptNumber: data.receipt_number ? String(data.receipt_number) : null,
    licenseKey: data.license_key ? String(data.license_key) : null,
    currentExpiresAt: data.current_expires_at ? String(data.current_expires_at) : null,
    licenseEffect: data.license_effect ? String(data.license_effect) : null,
    effectDays: data.effect_days == null ? null : Number(data.effect_days),
    generatedReward: data.generated_reward as PaymentCancellationPreview["generatedReward"],
    appliedReferralRewards: Number(data.applied_referral_rewards ?? 0),
    appliedReferralDays: Number(data.applied_referral_days ?? 0),
    licenseCanRevertAutomatically: Boolean(data.license_can_revert_automatically),
    licenseRequiresReview: Boolean(data.license_requires_review),
    alreadyCancelled: Boolean(data.already_cancelled),
    result: data.result as PaymentCancellationPreview["result"],
    licenseAction: data.license_action ? String(data.license_action) : undefined,
  };
}

function mapBillingReceipt(data: Record<string, unknown>): BillingReceipt {
  return {
    receiptId: String(data.receipt_id),
    receiptNumber: String(data.receipt_number),
    paymentId: String(data.payment_id),
    licenseId: String(data.license_id),
    projectId: String(data.project_id),
    projectName: String(data.project_name),
    clientName: String(data.client_name),
    clientEmail: String(data.client_email),
    maskedLicenseKey: String(data.masked_license_key),
    previousPlan: String(data.previous_plan),
    plan: String(data.plan),
    planName: String(data.plan_name),
    durationDays: data.duration_days == null ? null : Number(data.duration_days),
    listPrice: Number(data.list_price),
    amount: Number(data.amount),
    currency: data.currency as BillingReceipt["currency"],
    method: data.method as BillingReceipt["method"],
    reference: String(data.reference),
    chargedAt: String(data.charged_at),
    startedAt: String(data.started_at),
    expiresAt: data.expires_at ? String(data.expires_at) : null,
    status: data.status as BillingReceipt["status"],
    maxDevices: Number(data.max_devices),
    operatorEmail: String(data.operator_email),
    notes: data.notes ? String(data.notes) : null,
    whatsapp: data.whatsapp ? String(data.whatsapp) : null,
    supportEmail: data.support_email ? String(data.support_email) : null,
    applicationRule: data.application_rule as BillingReceipt["applicationRule"],
    identitySnapshot: data.identity_snapshot as BillingReceipt["identitySnapshot"],
    isTest: Boolean(data.is_test),
  };
}

function mapWhatsAppSettings(data: Record<string, unknown>): WhatsAppSettings {
  return {
    projectId: String(data.project_id),
    fallbackNumber: data.fallback_number ? String(data.fallback_number) : "",
    supportNumber: data.support_number ? String(data.support_number) : "",
    paymentNumber: data.payment_number ? String(data.payment_number) : "",
    supportButtonText: String(data.support_button_text),
    paymentButtonText: String(data.payment_button_text),
    supportTemplate: String(data.support_template),
    paymentTemplate: String(data.payment_template),
    supportEnabled: Boolean(data.support_enabled),
    paymentEnabled: Boolean(data.payment_enabled),
    version: Number(data.version),
    updatedAt: String(data.updated_at),
  };
}

type LicenseRow = {
  id: string;
  project_id: string;
  user_id: string;
  license_key: string;
  license_type: string;
  plan: string;
  status: string;
  duration_days: number | null;
  max_devices: number;
  features: Record<string, unknown> | null;
  notes: string | null;
  activated_at: string | null;
  expires_at: string | null;
  last_validation: string | null;
  revoked_at: string | null;
  created_at: string;
  user_email?: string;
  active_devices?: number;
};

type PlanRow = {
  project_id?: string;
  code: string;
  name: string;
  license_type: string;
  duration_days: number | null;
  price: number | string;
  currency: string;
  max_devices: number;
  features: Record<string, unknown> | null;
  description: string | null;
  active: boolean;
  is_featured: boolean;
};

type PaymentRow = {
  id: string;
  amount: number | string;
  list_price: number | string;
  discount: number | string;
  plan: string;
  currency: string;
  method: ServicePayment["method"];
  reference: string;
  recorded_by: string;
  created_at: string;
  paid_status: ServicePayment["status"];
  notes: string | null;
  user_email: string;
  license_key: string | null;
  license_id: string | null;
  operator_label: string | null;
  has_receipt: boolean;
  plan_name: string | null;
  preinvoice_id: string | null;
  is_test: boolean;
};

type ClientRow = {
  user_id: string;
  email: string;
  display_name: string | null;
  phone: string | null;
  avatar_url: string | null;
  registered_at: string;
  license_id: string | null;
  license_key: string | null;
  plan: string | null;
  status: string | null;
  activated_at: string | null;
  expires_at: string | null;
  max_devices: number | null;
  active_devices: number | string;
  last_payment_at: string | null;
  last_payment_amount: number | string | null;
  last_payment_currency: string | null;
  last_renewed_at: string | null;
};

type AuditEventRow = {
  id: number | string;
  actor_id: string | null;
  actor_email: string | null;
  action: string;
  entity_type: string;
  entity_id: string | null;
  metadata: Record<string, unknown> | null;
  ip_address: string | null;
  user_agent: string | null;
  created_at: string;
};
type BusinessAuditEventRow = AuditEventRow & {
  actor_name: string;
  actor_role: string;
  action_label: string;
  area: BusinessAuditEvent["area"];
  importance: BusinessAuditEvent["importance"];
  entity_label: string;
  reason: string | null;
  total_count: number | string;
};

type UsageAnalyticsRow = {
  metric_date: string;
  new_users: number | string;
  trials: number | string;
  paid_licenses: number | string;
  active_users: number | string;
  weekly_active_users: number | string;
  monthly_active_users: number | string;
  logins: number | string;
  renewals: number | string;
  expired: number | string;
  revenue_cup: number | string;
  revenue_usd: number | string;
  revenue_eur: number | string;
};

function mapLicense(license: LicenseRow): ServiceLicense {
  return {
    id: license.id,
    projectId: license.project_id,
    userId: license.user_id,
    key: license.license_key,
    licenseType: license.license_type,
    plan: license.plan,
    status: license.status as LicenseStatus,
    durationDays: license.duration_days,
    maxDevices: license.max_devices,
    features: license.features ?? {},
    notes: license.notes,
    activatedAt: license.activated_at,
    expiresAt: license.expires_at,
    lastValidation: license.last_validation,
    revokedAt: license.revoked_at,
    createdAt: license.created_at,
    userEmail: license.user_email ?? "",
    activeDevices: Number(license.active_devices ?? 0),
  };
}

export const supabaseServices: AdminServices = {
  provider: "supabase",
  projects: {
    async list() {
      const { data, error } = await getSupabaseClient()
        .from("projects")
        .select("id,name,slug,description,status,created_at,color,icon_url")
        .order("created_at", { ascending: false });
      throwIfError(error);

      return (data ?? []).map((project): Project => ({
        id: project.id,
        name: project.name,
        slug: project.slug,
        description: project.description ?? "",
        status: project.status,
        createdAt: project.created_at,
        color: project.color,
        iconUrl: project.icon_url ?? null,
      }));
    },
    async settings(projectId) {
      const { data, error } = await getSupabaseClient()
        .from("projects")
        .select(
          "notify_license_expiry,auto_renew_verified_payments,logo_url,icon_url,primary_color,secondary_color,whatsapp,support_email,website_url,privacy_url,terms_url,currency,trial_days,payment_methods,minimum_version,maintenance_mode,force_update,welcome_message",
        )
        .eq("id", projectId)
        .single();
      throwIfError(error);
      if (!data) throw new Error("No se encontró el proyecto.");
      return {
        notifyLicenseExpiry: data.notify_license_expiry,
        autoRenewVerifiedPayments: data.auto_renew_verified_payments,
        logoUrl: data.logo_url ?? "",
        iconUrl: data.icon_url ?? "",
        primaryColor: data.primary_color,
        secondaryColor: data.secondary_color,
        whatsapp: data.whatsapp ?? "",
        supportEmail: data.support_email ?? "",
        websiteUrl: data.website_url ?? "",
        privacyUrl: data.privacy_url ?? "",
        termsUrl: data.terms_url ?? "",
        currency: data.currency as Currency,
        trialDays: data.trial_days,
        paymentMethods: data.payment_methods as ServicePayment["method"][],
        minimumVersion: data.minimum_version ?? "",
        maintenanceMode: data.maintenance_mode,
        forceUpdate: data.force_update,
        welcomeMessage: data.welcome_message ?? "",
      };
    },
    async uploadBrandAsset(projectId, kind, file, options) {
      await requireOnline("Subir un recurso de marca");
      const extension =
        kind === "logo" && file.type === "image/png"
          ? "png"
          : kind === "logo" && file.type === "image/webp"
            ? "webp"
            : kind === "favicon" && file.type === "image/png"
              ? "png"
              : null;
      if (!extension) {
        throw new Error(
          kind === "logo"
            ? "El logo completo debe ser un archivo PNG o WEBP."
            : "El icono maestro debe ser un archivo PNG.",
        );
      }
      if (file.size > 2 * 1024 * 1024) throw new Error("El archivo no puede superar 2 MB.");

      const variants =
        kind === "favicon"
          ? await generateProjectIconVariants(file, options?.iconBackgroundColor ?? "#111111")
          : [];
      const assetId = crypto.randomUUID();
      const objectPath = `${projectId}/${kind}-${assetId}.${extension}`;
      const client = getSupabaseClient();
      const { error } = await client.storage.from("project-branding").upload(objectPath, file, {
        cacheControl: "31536000",
        contentType: file.type,
        upsert: false,
      });
      throwIfError(error);

      if (kind === "favicon") {
        const uploads = await Promise.all(
          variants.map((variant) =>
            client.storage
              .from("project-branding")
              .upload(`${projectId}/favicon-${assetId}/${variant.name}`, variant.blob, {
                cacheControl: "31536000",
                contentType: "image/png",
                upsert: false,
              }),
          ),
        );
        const failedUpload = uploads.find(({ error: uploadError }) => uploadError);
        if (failedUpload?.error) throwIfError(failedUpload.error);
      }

      return client.storage.from("project-branding").getPublicUrl(objectPath).data.publicUrl;
    },
    async update(projectId, changes) {
      await requireOnline("Actualizar la configuración del proyecto");
      const { error } = await getSupabaseClient().rpc("admin_update_project_settings", {
        target_project_id: projectId,
        target_name: changes.name,
        target_description: changes.description,
        target_notify_license_expiry: changes.notifyLicenseExpiry,
        target_auto_renew_verified_payments: changes.autoRenewVerifiedPayments,
        target_logo_url: changes.logoUrl,
        target_icon_url: changes.iconUrl,
        target_primary_color: changes.primaryColor,
        target_secondary_color: changes.secondaryColor,
        target_whatsapp: changes.whatsapp,
        target_support_email: changes.supportEmail,
        target_website_url: changes.websiteUrl,
        target_privacy_url: changes.privacyUrl,
        target_terms_url: changes.termsUrl,
        target_currency: changes.currency,
        target_trial_days: changes.trialDays,
        target_payment_methods: changes.paymentMethods,
        target_minimum_version: changes.minimumVersion,
        target_maintenance_mode: changes.maintenanceMode,
        target_force_update: changes.forceUpdate,
        target_welcome_message: changes.welcomeMessage,
      });
      throwIfError(error);
    },
    async whatsappSettings(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_whatsapp_settings", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return mapWhatsAppSettings(row);
    },
    async updateWhatsAppSettings(projectId, settings) {
      await requireOnline("Actualizar la configuración de WhatsApp");
      const { data, error } = await getSupabaseClient().rpc("admin_update_whatsapp_settings", {
        target_project_id: projectId,
        target_fallback_number: settings.fallbackNumber,
        target_support_number: settings.supportNumber,
        target_payment_number: settings.paymentNumber,
        target_support_button_text: settings.supportButtonText,
        target_payment_button_text: settings.paymentButtonText,
        target_support_template: settings.supportTemplate,
        target_payment_template: settings.paymentTemplate,
        target_support_enabled: settings.supportEnabled,
        target_payment_enabled: settings.paymentEnabled,
      });
      throwIfError(error);
      return mapWhatsAppSettings(data as Record<string, unknown>);
    },
  },
  projectMembers: {
    async list(projectId) {
      const client = getSupabaseClient();
      const { data, error } = await client
        .from("project_members")
        .select("user_id,role")
        .eq("project_id", projectId)
        .order("created_at", { ascending: true });
      throwIfError(error);

      const members = data ?? [];
      if (members.length === 0) return [];

      const { data: profiles, error: profilesError } = await client
        .from("profiles")
        .select("id,email,display_name,avatar_url")
        .in(
          "id",
          members.map((member) => member.user_id),
        );
      throwIfError(profilesError);

      const profilesById = new Map((profiles ?? []).map((profile) => [profile.id, profile]));

      return members.map((member): Employee => {
        const profile = profilesById.get(member.user_id);
        return {
          id: member.user_id,
          name: profile?.display_name || profile?.email || "Usuario",
          email: profile?.email ?? "",
          avatarUrl: profile?.avatar_url ?? null,
          role: member.role,
          projectIds: [projectId],
        };
      });
    },
    async permissions(projectId) {
      const { data, error } = await getSupabaseClient().rpc("get_my_project_permissions", {
        target_project_id: projectId,
      });
      throwIfError(error);
      return ((data ?? []) as Array<{ permission_code: ProjectPermission }>).map(
        (row) => row.permission_code,
      );
    },
    async add(projectId, email, role) {
      await requireOnline("Agregar un miembro al proyecto");
      const { error } = await getSupabaseClient().rpc("admin_upsert_project_member", {
        target_project_id: projectId,
        target_email: email.trim(),
        target_role: role,
      });
      throwIfError(error);
    },
    async remove(projectId, userId) {
      await requireOnline("Eliminar un miembro del proyecto");
      const { error } = await getSupabaseClient().rpc("admin_remove_project_member", {
        target_project_id: projectId,
        target_user_id: userId,
      });
      throwIfError(error);
    },
  },
  licenses: {
    async listClients(projectId) {
      const client = getSupabaseClient();

      const [clientsResponse, adoptionResponse] = await Promise.all([
        client.rpc("admin_list_registered_clients", {
          target_project_id: projectId,
        }),
        client.rpc("admin_list_client_adoption", {
          target_project_id: projectId,
        }),
      ]);

      throwIfError(clientsResponse.error);
      throwIfError(adoptionResponse.error);

      const adoptionByUserId = new Map<
        string,
        { score: number; level: string; usageProfile: string }
      >(
        (
          (adoptionResponse.data ?? []) as Array<{
            user_id: string;
            score: number | string;
            level: string;
            usage_profile: string;
          }>
        ).map(
          (row) =>
            [
              String(row.user_id),
              {
                score: Number(row.score ?? 0),
                level: String(row.level ?? "Sin actividad"),
                usageProfile: String(row.usage_profile ?? "Sin actividad"),
              },
            ] as const,
        ),
      );

      const rows = (clientsResponse.data ?? []) as ClientRow[];

      return rows.map((client: ClientRow): ServiceClient => {
        const adoption = adoptionByUserId.get(client.user_id);

        return {
          userId: client.user_id,
          email: client.email,
          displayName: client.display_name ?? client.email,
          phone: client.phone,
          avatarUrl: client.avatar_url,
          registeredAt: client.registered_at,
          licenseId: client.license_id,
          licenseKey: client.license_key,
          plan: client.plan,
          status: client.status as LicenseStatus | null,
          activatedAt: client.activated_at,
          expiresAt: client.expires_at,
          maxDevices: Number(client.max_devices ?? 0),
          activeDevices: Number(client.active_devices),
          lastPaymentAt: client.last_payment_at,
          lastPaymentAmount:
            client.last_payment_amount == null ? null : Number(client.last_payment_amount),
          lastPaymentCurrency: client.last_payment_currency as Currency | null,
          lastRenewedAt: client.last_renewed_at,
          adoptionScore: adoption?.score ?? 0,
          adoptionLevel: adoption?.level ?? "Sin actividad",
          usageProfile: adoption?.usageProfile ?? "Sin actividad",
        };
      });
    },
    async setClientStatus(projectId, userId, status, reason) {
      await requireOnline("Cambiar el estado de una licencia");
      const { data, error } = await getSupabaseClient().rpc("admin_set_client_license_status", {
        target_project_id: projectId,
        target_user_id: userId,
        target_status: status,
        target_reason: reason?.trim() || null,
      });
      throwIfError(error);
      if (!data) throw new Error("No se pudo actualizar la licencia.");
      return mapLicense(data);
    },
    async list(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_licenses", {
        target_project_id: projectId,
      });
      throwIfError(error);

      return (data ?? []).map(mapLicense);
    },
    async listTypes() {
      const { data, error } = await getSupabaseClient()
        .from("license_types")
        .select(
          "code,name,default_duration_days,allows_custom_duration,never_expires,default_max_devices,default_features",
        )
        .order("name");
      throwIfError(error);

      return (data ?? []).map((licenseType): LicenseType => ({
        code: licenseType.code,
        name: licenseType.name,
        defaultDurationDays: licenseType.default_duration_days,
        allowsCustomDuration: licenseType.allows_custom_duration,
        neverExpires: licenseType.never_expires,
        defaultMaxDevices: licenseType.default_max_devices,
        defaultFeatures: licenseType.default_features ?? {},
      }));
    },
    async listPlans(projectId) {
      const { data, error } = await getSupabaseClient()
        .from("license_plans")
        .select(
          "project_id,code,name,license_type,duration_days,price,currency,max_devices,features,description,active,is_featured",
        )
        .eq("project_id", projectId)
        .order("name");
      throwIfError(error);

      return (data ?? []).map((plan: PlanRow): LicensePlan => ({
        projectId: plan.project_id,
        code: plan.code,
        name: plan.name,
        licenseType: plan.license_type ?? "monthly",
        durationDays: plan.duration_days ?? null,
        price: Number(plan.price ?? 0),
        currency: (plan.currency ?? "CUP") as Currency,
        maxDevices: plan.max_devices,
        features: plan.features ?? {},
        description: plan.description ?? null,
        isActive: plan.active ?? true,
        isFeatured: plan.is_featured ?? false,
      }));
    },
    async renew(licenseId, durationDays, note) {
      await requireOnline("Renovar una licencia");
      const { data, error } = await getSupabaseClient().rpc("renew_license", {
        target_license_id: licenseId,
        requested_duration_days: durationDays ?? null,
        renewal_note: note ?? null,
      });
      throwIfError(error);
      return mapLicense(data);
    },
    async validate(projectId, licenseKey, deviceFingerprint) {
      const { data, error } = await getSupabaseClient().rpc("validate_license", {
        target_project_id: projectId,
        target_license_key: licenseKey,
        target_device_fingerprint: deviceFingerprint,
      });
      throwIfError(error);
      return data as LicenseValidationResult;
    },
    async create(input: CreateLicenseInput) {
      await requireOnline("Crear una licencia");
      const { data, error } = await getSupabaseClient().rpc("admin_create_license", {
        target_project_id: input.projectId,
        target_email: input.email,
        target_license_type: input.licenseType,
        target_plan: input.plan,
        target_status: input.status,
        target_duration_days: input.durationDays ?? null,
        target_activated_at: input.activatedAt ?? new Date().toISOString(),
        target_max_devices: input.maxDevices ?? null,
        target_features: input.features ?? null,
        target_notes: input.notes ?? null,
        target_license_key: input.licenseKey ?? null,
      });
      throwIfError(error);
      return mapLicense(data);
    },
    async update(licenseId, operation, payload) {
      await requireOnline("Actualizar una licencia");
      const { data, error } = await getSupabaseClient().rpc("admin_update_license", {
        target_license_id: licenseId,
        operation,
        payload,
      });
      throwIfError(error);
      return mapLicense(data);
    },
    async listDevices(licenseId) {
      const { data, error } = await getSupabaseClient()
        .from("license_devices")
        .select("id,license_id,first_seen_at,last_seen_at,revoked_at")
        .eq("license_id", licenseId)
        .order("last_seen_at", { ascending: false });
      throwIfError(error);
      return (data ?? []).map((device): LicenseDevice => ({
        id: device.id,
        licenseId: device.license_id,
        firstSeenAt: device.first_seen_at,
        lastSeenAt: device.last_seen_at,
        revokedAt: device.revoked_at,
      }));
    },
    async listHistory(licenseId) {
      const client = getSupabaseClient();
      const { data, error } = await client
        .from("license_audit_log")
        .select("id,license_id,action,detail,actor_id,metadata,created_at")
        .eq("license_id", licenseId)
        .order("created_at", { ascending: false });
      throwIfError(error);
      const actorIds = [...new Set((data ?? []).map((entry) => entry.actor_id).filter(Boolean))];
      const { data: actors, error: actorError } = actorIds.length
        ? await client.from("profiles").select("id,email").in("id", actorIds)
        : { data: [], error: null };
      throwIfError(actorError);
      const actorEmails = new Map((actors ?? []).map((actor) => [actor.id, actor.email]));
      return (data ?? []).map((entry): LicenseAuditEntry => ({
        id: entry.id,
        licenseId: entry.license_id,
        action: entry.action,
        detail: entry.detail,
        actorId: entry.actor_id,
        actorEmail: actorEmails.get(entry.actor_id),
        metadata: entry.metadata ?? {},
        createdAt: entry.created_at,
      }));
    },
    async manageDevice(deviceId, operation, reason) {
      await requireOnline("Gestionar un dispositivo");
      const { error } = await getSupabaseClient().rpc("admin_manage_license_device", {
        target_device_id: deviceId,
        operation,
        reason: reason ?? null,
      });
      throwIfError(error);
    },
    async resetDevices(licenseId, reason) {
      await requireOnline("Restablecer dispositivos de licencia");
      const { data, error } = await getSupabaseClient().rpc("admin_reset_license_devices", {
        target_license_id: licenseId,
        reason,
      });
      throwIfError(error);
      return Number(data);
    },
    async listAdminPlans(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_license_plans", {
        target_project_id: projectId,
      });
      throwIfError(error);
      return (data ?? []).map((plan: PlanRow): LicensePlan => ({
        projectId,
        code: plan.code,
        name: plan.name,
        licenseType: plan.license_type,
        durationDays: plan.duration_days,
        price: Number(plan.price),
        currency: plan.currency as Currency,
        maxDevices: plan.max_devices,
        features: plan.features ?? {},
        description: plan.description,
        isActive: plan.active,
        isFeatured: plan.is_featured,
      }));
    },
    async savePlan(projectId, plan) {
      await requireOnline("Guardar un plan");
      const { data, error } = await getSupabaseClient().rpc("admin_save_license_plan", {
        target_project_id: projectId,
        target_code: plan.code,
        target_name: plan.name,
        target_license_type: plan.licenseType,
        target_duration_days: plan.durationDays,
        target_price: plan.price,
        target_currency: plan.currency,
        target_max_devices: plan.maxDevices,
        target_features: plan.features,
        target_description: plan.description,
        target_is_active: plan.isActive,
        target_is_featured: plan.isFeatured,
      });
      throwIfError(error);
      return {
        projectId,
        code: data.code,
        name: data.name,
        licenseType: data.license_type,
        durationDays: data.duration_days,
        price: Number(data.price),
        currency: data.currency as Currency,
        maxDevices: data.max_devices,
        features: data.features ?? {},
        description: data.description,
        isActive: data.active,
        isFeatured: data.is_featured,
      };
    },
    async deleteInactivePlan(projectId, planCode) {
      await requireOnline("Eliminar un plan inactivo");
      const { data, error } = await getSupabaseClient().rpc("admin_delete_inactive_license_plan", {
        target_project_id: projectId,
        target_plan_code: planCode,
      });
      throwIfError(error);
      return { reassignedLicenses: Number(data?.reassigned_licenses ?? 0) };
    },
    async assignWithPayment(input: LicenseBillingInput) {
      await requireOnline("Asignar una licencia con pago");
      const { data, error } = await getSupabaseClient().rpc("admin_assign_license_with_payment", {
        target_project_id: input.projectId,
        target_email: input.email,
        target_plan: input.plan,
        target_started_at: input.startedAt,
        target_status: input.licenseStatus,
        target_method: input.method,
        target_reference: input.reference,
        target_notes: input.notes ?? null,
        target_override_amount: input.overrideAmount ?? null,
        target_adjustment_reason: input.adjustmentReason ?? null,
        target_payment_status: input.paymentStatus,
      });
      throwIfError(error);
      return mapLicense(data);
    },
    async renewWithPayment(input: LicenseBillingInput) {
      await requireOnline("Renovar una licencia con pago");
      const { data, error } = await getSupabaseClient().rpc("admin_renew_license_with_payment", {
        target_license_id: input.licenseId,
        target_plan: input.plan,
        target_method: input.method,
        target_reference: input.reference,
        target_notes: input.notes ?? null,
        target_override_amount: input.overrideAmount ?? null,
        target_adjustment_reason: input.adjustmentReason ?? null,
        target_payment_status: input.paymentStatus,
      });
      throwIfError(error);
      return mapLicense(data);
    },
  },
  payments: {
    async list(projectId) {
      const { data, error } = await getSupabaseClient()
        .from("payments")
        .select(
          "id,project_id,user_id,license_id,amount,currency,method,reference,recorded_by,created_at",
        )
        .eq("project_id", projectId)
        .order("created_at", { ascending: false });
      throwIfError(error);

      return (data ?? []).map((payment): ServicePayment => ({
        id: payment.id,
        projectId: payment.project_id,
        userId: payment.user_id,
        licenseId: payment.license_id ?? undefined,
        amount: Number(payment.amount),
        listPrice: Number(payment.amount),
        discount: 0,
        plan: "",
        currency: payment.currency as Currency,
        method: payment.method,
        reference: payment.reference,
        employeeId: payment.recorded_by,
        createdAt: payment.created_at,
        status: "paid",
        notes: null,
      }));
    },
    async listAdmin(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_license_payments", {
        target_project_id: projectId,
      });
      throwIfError(error);
      return (data ?? []).map((payment: PaymentRow): ServicePayment => ({
        id: payment.id,
        projectId,
        userId: "",
        licenseId: payment.license_id ?? undefined,
        amount: Number(payment.amount),
        listPrice: Number(payment.list_price),
        discount: Number(payment.discount),
        plan: payment.plan,
        currency: payment.currency as Currency,
        method: payment.method,
        reference: payment.reference,
        employeeId: payment.recorded_by,
        createdAt: payment.created_at,
        status: payment.paid_status,
        notes: payment.notes,
        userEmail: payment.user_email,
        licenseKey: payment.license_key ?? undefined,
        operatorLabel: payment.operator_label ?? payment.recorded_by,
        hasReceipt: payment.has_receipt,
        planName: payment.plan_name ?? payment.plan,
        preinvoiceId: payment.preinvoice_id,
        isTest: payment.is_test,
      }));
    },
    async record(input) {
      await requireOnline("Registrar un pago");
      const { data, error } = await getSupabaseClient().rpc("admin_record_license_payment", {
        target_license_id: input.licenseId,
        target_plan: input.plan,
        target_method: input.method,
        target_reference: input.reference,
        target_notes: input.notes ?? null,
        target_override_amount: input.overrideAmount ?? null,
        target_adjustment_reason: input.adjustmentReason ?? null,
        target_payment_status: input.paymentStatus,
      });
      throwIfError(error);
      return {
        id: data.id,
        projectId: data.project_id,
        userId: data.user_id,
        licenseId: data.license_id,
        amount: Number(data.amount),
        listPrice: Number(data.list_price),
        discount: Number(data.discount),
        plan: data.plan,
        currency: data.currency as Currency,
        method: data.method,
        reference: data.reference,
        employeeId: data.recorded_by,
        createdAt: data.created_at,
        status: data.status,
        notes: data.notes,
      };
    },
    async updateStatus(paymentId, status, notes) {
      await requireOnline("Cambiar el estado de un pago");
      const { data, error } = await getSupabaseClient().rpc("admin_update_payment_status", {
        target_payment_id: paymentId,
        target_status: status,
        target_notes: notes ?? null,
      });
      throwIfError(error);
      return {
        id: data.id,
        projectId: data.project_id,
        userId: data.user_id,
        licenseId: data.license_id,
        amount: Number(data.amount),
        listPrice: Number(data.list_price),
        discount: Number(data.discount),
        plan: data.plan,
        currency: data.currency as Currency,
        method: data.method,
        reference: data.reference,
        employeeId: data.recorded_by,
        createdAt: data.created_at,
        status: data.status,
        notes: data.notes,
      };
    },
    async update(input) {
      await requireOnline("Actualizar un pago");
      const { data, error } = await getSupabaseClient().rpc("admin_update_payment_record", {
        target_payment_id: input.paymentId,
        target_amount: input.amount,
        target_currency: input.currency,
        target_method: input.method,
        target_reference: input.reference,
        target_status: input.status,
        target_notes: input.notes ?? null,
        target_adjustment_reason: input.adjustmentReason,
      });
      throwIfError(error);
      return {
        id: data.id,
        projectId: data.project_id,
        userId: data.user_id,
        licenseId: data.license_id,
        amount: Number(data.amount),
        listPrice: Number(data.list_price),
        discount: Number(data.discount),
        plan: data.plan,
        currency: data.currency as Currency,
        method: data.method,
        reference: data.reference,
        employeeId: data.recorded_by,
        createdAt: data.created_at,
        status: data.status,
        notes: data.notes,
      };
    },
    async remove(paymentId, reason) {
      await requireOnline("Eliminar un pago");
      const { error } = await getSupabaseClient().rpc("admin_delete_payment_record", {
        target_payment_id: paymentId,
        target_reason: reason,
      });
      throwIfError(error);
    },
    async previewCancellation(paymentId) {
      const { data, error } = await getSupabaseClient().rpc("admin_preview_payment_cancellation", {
        target_payment_id: paymentId,
      });
      throwIfError(error);
      return mapPaymentCancellationPreview(data as Record<string, unknown>);
    },
    async cancelSafe(paymentId, reason) {
      await requireOnline("Cancelar un pago");
      const { data, error } = await getSupabaseClient().rpc("admin_cancel_payment_safe", {
        target_payment_id: paymentId,
        target_reason: reason,
      });
      throwIfError(error);
      return mapPaymentCancellationPreview(data as Record<string, unknown>);
    },
    async previewCharge(licenseId, plan, applicationRule) {
      const { data, error } = await getSupabaseClient().rpc("admin_preview_charge_plan", {
        target_license_id: licenseId,
        target_plan: plan,
        target_rule: applicationRule,
      });
      throwIfError(error);
      return mapBillingPreview(data as Record<string, unknown>);
    },
    async chargeAndAssign(input) {
      await requireOnline("Cobrar y asignar una licencia");
      const { data, error } = await getSupabaseClient().rpc(
        "admin_charge_and_assign_plan_with_client_phone",
        {
          target_license_id: input.licenseId,
          target_plan: input.plan,
          target_amount: input.amount,
          target_method: input.method,
          target_reference: input.reference ?? null,
          target_charged_at: input.chargedAt,
          target_notes: input.notes ?? null,
          target_application_rule: input.applicationRule,
          target_idempotency_key: input.idempotencyKey,
          target_client_phone: input.clientWhatsapp ?? null,
          target_confirm_phone_change: input.confirmClientWhatsappChange ?? false,
        },
      );
      throwIfError(error);
      return mapBillingReceipt(data as Record<string, unknown>);
    },
    async receipt(paymentId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_billing_receipt", {
        target_payment_id: paymentId,
      });
      throwIfError(error);
      return mapBillingReceipt(data as Record<string, unknown>);
    },
    async repairReceipt(paymentId) {
      await requireOnline("Reparar un recibo");
      const { data, error } = await getSupabaseClient().rpc(
        "admin_repair_missing_billing_receipt",
        { target_payment_id: paymentId },
      );
      throwIfError(error);
      return mapBillingReceipt(data as Record<string, unknown>);
    },
  },
  licenseAuditLog: {
    async list(projectId) {
      const { data, error } = await getSupabaseClient()
        .from("license_audit_log")
        .select("id,project_id,action,detail,actor_id,created_at")
        .eq("project_id", projectId)
        .order("created_at", { ascending: false });
      throwIfError(error);

      return (data ?? []).map((entry): HistoryEntry => ({
        id: entry.id,
        projectId: entry.project_id,
        action: entry.action,
        detail: entry.detail,
        actor: entry.actor_id,
        createdAt: entry.created_at,
      }));
    },
  },
  audit: {
    async list(projectId, limit = 100) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_audit_events", {
        target_project_id: projectId,
        target_limit: limit,
      });
      throwIfError(error);

      return (data ?? []).map((entry: AuditEventRow) => ({
        id: Number(entry.id),
        actorId: entry.actor_id,
        actorEmail: entry.actor_email,
        action: entry.action,
        entityType: entry.entity_type,
        entityId: entry.entity_id,
        metadata: entry.metadata ?? {},
        ipAddress: entry.ip_address,
        userAgent: entry.user_agent,
        createdAt: entry.created_at,
      }));
    },

    async listBusiness(projectId, from, to, limit = 2000) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_business_audit_events", {
        target_project_id: projectId,
        target_from: from,
        target_to: to,
        target_limit: limit,
      });

      throwIfError(error);

      return ((data ?? []) as BusinessAuditEventRow[]).map((entry): BusinessAuditEvent => ({
        id: Number(entry.id),
        actorId: entry.actor_id,
        actorEmail: entry.actor_email,
        actorName: entry.actor_name,
        actorRole: entry.actor_role,
        action: entry.action,
        actionLabel: entry.action_label,
        area: entry.area,
        importance: entry.importance,
        entityType: entry.entity_type,
        entityLabel: entry.entity_label,
        entityId: entry.entity_id,
        reason: entry.reason,
        metadata: entry.metadata ?? {},
        ipAddress: entry.ip_address,
        userAgent: entry.user_agent,
        createdAt: entry.created_at,
        totalCount: Number(entry.total_count),
      }));
    },
  },
  usageAnalytics: {
    async series(projectId, filters) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_usage_analytics", {
        target_project_id: projectId,
        target_from: filters.from,
        target_to: filters.to,
        target_plan: filters.plan ?? null,
        target_license_status: filters.licenseStatus ?? null,
        target_source: filters.source ?? null,
        target_campaign: filters.campaign ?? null,
        target_app_version: filters.appVersion ?? null,
      });
      throwIfError(error);
      return ((data ?? []) as UsageAnalyticsRow[]).map((row): UsageAnalyticsDay => ({
        date: row.metric_date,
        newUsers: Number(row.new_users),
        trials: Number(row.trials),
        paidLicenses: Number(row.paid_licenses),
        activeUsers: Number(row.active_users),
        weeklyActiveUsers: Number(row.weekly_active_users),
        monthlyActiveUsers: Number(row.monthly_active_users),
        logins: Number(row.logins),
        renewals: Number(row.renewals),
        expired: Number(row.expired),
        revenueCUP: Number(row.revenue_cup),
        revenueUSD: Number(row.revenue_usd),
        revenueEUR: Number(row.revenue_eur),
      }));
    },
    async dimensions(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_usage_dimensions", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const result = (data ?? {}) as {
        sources?: string[];
        campaigns?: string[];
        versions?: string[];
      };
      return {
        sources: result.sources ?? [],
        campaigns: result.campaigns ?? [],
        versions: result.versions ?? [],
      };
    },
    async retention(projectId, filters) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_retention_metrics", {
        target_project_id: projectId,
        target_plan: filters.plan ?? null,
        target_source: filters.source ?? null,
        target_campaign: filters.campaign ?? null,
      });
      throwIfError(error);
      const row = data as Record<string, number>;
      return {
        cohortCount: Number(row.cohort_count ?? 0),
        eligible7: Number(row.eligible_7 ?? 0),
        eligible30: Number(row.eligible_30 ?? 0),
        retained7: Number(row.retained_7 ?? 0),
        retained30: Number(row.retained_30 ?? 0),
        retention7Rate: Number(row.retention_7_rate ?? 0),
        retention30Rate: Number(row.retention_30_rate ?? 0),
        trialUsers: Number(row.trial_users ?? 0),
        paidUsers: Number(row.paid_users ?? 0),
        trialToPaidRate: Number(row.trial_to_paid_rate ?? 0),
      } satisfies RetentionMetrics;
    },
  },
  commercial: {
    async listLeads(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_commercial_leads", {
        target_project_id: projectId,
      });
      throwIfError(error);
      return ((data ?? []) as Array<Record<string, unknown>>).map((row): CommercialLead => ({
        id: String(row.id),
        name: String(row.name),
        phone: String(row.phone),
        email: row.email as string | null,
        source: row.source as CommercialLead["source"],
        medium: row.medium as string | null,
        campaign: row.campaign as string | null,
        referralCode: row.referral_code as string | null,
        referredByUserId: row.referred_by_user_id as string | null,
        referredByName: row.referred_by_name as string | null,
        status: row.status as CommercialLead["status"],
        notes: row.notes as string | null,
        responsibleId: row.responsible_id as string | null,
        responsibleName: row.responsible_name as string | null,
        userId: row.user_id as string | null,
        createdAt: String(row.created_at),
        lastInteractionAt: row.last_interaction_at as string | null,
        nextActionAt: row.next_action_at as string | null,
        registered: Boolean(row.registered),
        trialStarted: Boolean(row.trial_started),
        paid: Boolean(row.paid),
        renewalCount: Number(row.renewal_count),
        revenue: (row.revenue ?? {}) as Record<string, number>,
      }));
    },
    async saveLead(projectId, input) {
      await requireOnline("Guardar lead comercial");
      const { data, error } = await getSupabaseClient().rpc("admin_save_commercial_lead", {
        target_project_id: projectId,
        target_lead_id: input.id ?? null,
        target_name: input.name,
        target_phone: input.phone,
        target_email: input.email ?? null,
        target_source: input.source,
        target_medium: input.medium ?? null,
        target_campaign_id: input.campaignId ?? null,
        target_campaign: input.campaign ?? null,
        target_referral_code: input.referralCode ?? null,
        target_referred_by_user_id: input.referredByUserId ?? null,
        target_status: input.status,
        target_notes: input.notes ?? null,
        target_responsible_id: input.responsibleId ?? null,
        target_next_action_at: input.nextActionAt ?? null,
        target_user_id: input.userId ?? null,
      });
      throwIfError(error);
      return String(data);
    },
    async addNote(projectId, leadId, note) {
      await requireOnline("Agregar nota comercial");
      const { error } = await getSupabaseClient().rpc("admin_add_commercial_lead_note", {
        target_project_id: projectId,
        target_lead_id: leadId,
        target_note: note,
      });
      throwIfError(error);
    },
    async listLeadHistory(projectId, leadId) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_commercial_lead_history", {
        target_project_id: projectId,
        target_lead_id: leadId,
      });
      throwIfError(error);
      return ((data ?? []) as Array<Record<string, unknown>>).map(
        (row): CommercialLeadHistoryEntry => ({
          id: row.id as string | number,
          eventType: String(row.event_type),
          previousValue: row.previous_value as string | null,
          newValue: row.new_value as string | null,
          note: row.note as string | null,
          actorId: String(row.actor_id),
          actorName: row.actor_name as string | null,
          actorEmail: row.actor_email as string | null,
          createdAt: String(row.created_at),
        }),
      );
    },
    async listCampaigns(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_commercial_campaigns", {
        target_project_id: projectId,
      });
      throwIfError(error);
      return ((data ?? []) as Array<Record<string, unknown>>).map((row): CommercialCampaign => ({
        id: String(row.id),
        name: String(row.name),
        source: row.source as CommercialCampaign["source"],
        medium: row.medium as string | null,
        status: row.status as CommercialCampaign["status"],
        startsAt: row.starts_at as string | null,
        endsAt: row.ends_at as string | null,
      }));
    },
    async saveCampaign(projectId, campaign) {
      await requireOnline("Guardar campaña comercial");
      const { data, error } = await getSupabaseClient().rpc("admin_save_commercial_campaign", {
        target_project_id: projectId,
        target_campaign_id: campaign.id ?? null,
        target_name: campaign.name,
        target_source: campaign.source,
        target_medium: campaign.medium,
        target_status: campaign.status,
        target_starts_at: campaign.startsAt,
        target_ends_at: campaign.endsAt,
      });
      throwIfError(error);
      return String(data);
    },
    async metrics(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_commercial_metrics", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        totalLeads: Number(row.total_leads),
        registered: Number(row.registered),
        trials: Number(row.trials),
        paid: Number(row.paid),
        notConverted: Number(row.not_converted),
        conversionRate: Number(row.conversion_rate),
        topSource: String(row.top_source ?? ""),
        topCampaign: String(row.top_campaign ?? ""),
      };
    },
  },
  foundations: {
    async settings(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_p0a_settings", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        projectId: String(row.project_id),
        baseCurrency: row.base_currency as P0ASettings["baseCurrency"],
        chargeCurrency: row.charge_currency as P0ASettings["chargeCurrency"],
        rateMode: row.rate_mode as P0ASettings["rateMode"],
        currentRate: Number(row.current_rate),
        rateSource: String(row.rate_source),
        rateUpdatedAt: String(row.rate_updated_at),
        testModeEnabled: Boolean(row.test_mode_enabled),
        referralRewardDays: Number(row.referral_reward_days),
        canManageSettings: Boolean(row.can_manage_settings),
        canManageWhatsapp: Boolean(row.can_manage_whatsapp),
      };
    },
    async updateExchangeSettings(projectId, input) {
      await requireOnline("Actualizar el tipo de cambio");
      const { data, error } = await getSupabaseClient().rpc("admin_set_exchange_settings", {
        target_project_id: projectId,
        target_base_currency: input.baseCurrency,
        target_charge_currency: input.chargeCurrency,
        target_rate_mode: input.rateMode,
        target_rate: input.currentRate,
        target_rate_source: input.rateSource,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        projectId: String(row.project_id),
        baseCurrency: row.base_currency as P0ASettings["baseCurrency"],
        chargeCurrency: row.charge_currency as P0ASettings["chargeCurrency"],
        rateMode: row.rate_mode as P0ASettings["rateMode"],
        currentRate: Number(row.current_rate),
        rateSource: String(row.rate_source),
        rateUpdatedAt: String(row.rate_updated_at),
        testModeEnabled: Boolean(row.test_mode_enabled),
        referralRewardDays: Number(row.referral_reward_days),
        canManageSettings: Boolean(row.can_manage_settings),
        canManageWhatsapp: Boolean(row.can_manage_whatsapp),
      };
    },
    async setTestMode(projectId, enabled) {
      await requireOnline("Actualizar el modo de pruebas");
      const { data, error } = await getSupabaseClient().rpc("admin_set_test_mode", {
        target_project_id: projectId,
        target_enabled: enabled,
      });
      throwIfError(error);
      return Boolean(data);
    },
    async setReferralRewardDays(projectId, rewardDays) {
      await requireOnline("Actualizar la recompensa por referidos");
      const { data, error } = await getSupabaseClient().rpc("admin_set_referral_reward_days", {
        target_project_id: projectId,
        target_reward_days: rewardDays,
      });
      throwIfError(error);
      return Number(data);
    },
    async marketplaceReferralRewardSettings(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_referral_reward_settings",
        {
          target_project_id: projectId,
        },
      );
      throwIfError(error);
      const row = Array.isArray(data) ? data[0] : (data as Record<string, unknown>);
      return {
        rewardMode: row.reward_mode as MarketplaceReferralRewardSettings["rewardMode"],
        rewardEnabled: Boolean(row.reward_enabled),
        rewardAmount: Number(row.reward_amount),
        rewardCurrency: row.reward_currency as MarketplaceReferralRewardSettings["rewardCurrency"],
        rewardRuleVersion: Number(row.reward_rule_version),
        rewardEffectiveAt: String(row.reward_effective_at),
      };
    },
    async setMarketplaceReferralRewardSettings(projectId, input) {
      await requireOnline("Actualizar la recompensa Marketplace por referidos");
      const { data, error } = await getSupabaseClient().rpc(
        "admin_set_marketplace_referral_reward_settings",
        {
          target_project_id: projectId,
          target_enabled: input.rewardEnabled,
          target_amount: input.rewardAmount,
          target_currency: input.rewardCurrency,
        },
      );
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        rewardMode: row.reward_mode as MarketplaceReferralRewardSettings["rewardMode"],
        rewardEnabled: Boolean(row.reward_enabled),
        rewardAmount: Number(row.reward_amount),
        rewardCurrency: row.reward_currency as MarketplaceReferralRewardSettings["rewardCurrency"],
        rewardRuleVersion: Number(row.reward_rule_version),
        rewardEffectiveAt: String(row.reward_effective_at),
      };
    },
    async exchangeRateHistory(projectId, limit = 100) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_exchange_rate_history", {
        target_project_id: projectId,
        target_limit: limit,
      });
      throwIfError(error);
      return ((data ?? []) as Array<Record<string, unknown>>).map(
        (row): ExchangeRateHistoryEntry => ({
          id: row.id as string | number,
          baseCurrency: row.base_currency as ExchangeRateHistoryEntry["baseCurrency"],
          chargeCurrency: row.charge_currency as ExchangeRateHistoryEntry["chargeCurrency"],
          rate: Number(row.rate),
          rateMode: row.rate_mode as ExchangeRateHistoryEntry["rateMode"],
          rateSource: String(row.rate_source),
          changedBy: row.changed_by ? String(row.changed_by) : null,
          createdAt: String(row.created_at),
        }),
      );
    },
    async createPreinvoice(input) {
      await requireOnline("Crear prefactura");
      const { data, error } = await getSupabaseClient().rpc("admin_create_preinvoice", {
        target_project_id: input.projectId,
        target_client_id: input.clientId,
        target_plan_code: input.planCode,
        target_charge_currency: input.chargeCurrency ?? null,
        target_exchange_rate: input.exchangeRate ?? null,
        target_rate_source: input.rateSource ?? null,
        target_is_test: input.isTest ?? false,
      });
      throwIfError(error);
      return String(data);
    },
    async listPreinvoices(projectId, includeTest = false) {
      const { data, error } = await getSupabaseClient().rpc("admin_list_preinvoices", {
        target_project_id: projectId,
        target_include_test: includeTest,
      });
      throwIfError(error);
      return ((data ?? []) as Array<Record<string, unknown>>).map((row): Preinvoice => ({
        id: String(row.id),
        number: Number(row.number),
        clientId: String(row.client_id),
        planCode: String(row.plan_code),
        basePrice: Number(row.base_price),
        baseCurrency: row.base_currency as Preinvoice["baseCurrency"],
        exchangeRate: Number(row.exchange_rate),
        exchangeRateSource: String(row.exchange_rate_source),
        chargeCurrency: row.charge_currency as Preinvoice["chargeCurrency"],
        chargeAmount: Number(row.charge_amount),
        status: row.status as Preinvoice["status"],
        isTest: Boolean(row.is_test),
        identitySnapshot: row.identity_snapshot as Preinvoice["identitySnapshot"],
        planSnapshot: row.plan_snapshot as Record<string, unknown>,
        issuedAt: String(row.issued_at),
        expiresAt: String(row.expires_at),
        paidPaymentId: row.paid_payment_id ? String(row.paid_payment_id) : null,
        createdBy: String(row.created_by),
        createdAt: String(row.created_at),
      }));
    },
    async previewPreinvoiceConfirmation(projectId, preinvoiceId, chargedAt) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_preview_preinvoice_confirmation",
        {
          target_project_id: projectId,
          target_preinvoice_id: preinvoiceId,
          target_charged_at: chargedAt,
        },
      );
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        preinvoiceId: String(row.preinvoice_id),
        clientId: String(row.client_id),
        planName: String(row.plan_name),
        previousExpiresAt: row.previous_expires_at ? String(row.previous_expires_at) : null,
        newStartedAt: String(row.new_started_at),
        newExpiresAt: row.new_expires_at ? String(row.new_expires_at) : null,
        expectedAmount: Number(row.expected_amount),
        currency: row.currency as Currency,
        exchangeRate: Number(row.exchange_rate),
        exchangeRateSource: String(row.exchange_rate_source),
        expiresAt: String(row.expires_at),
        isTest: Boolean(row.is_test),
      };
    },
    async confirmPreinvoicePayment(input) {
      await requireOnline("Confirmar prefactura");
      const { data, error } = await getSupabaseClient().rpc("admin_confirm_preinvoice_payment", {
        target_project_id: input.projectId,
        target_preinvoice_id: input.preinvoiceId,
        target_received_amount: input.receivedAmount,
        target_currency: input.currency,
        target_method: input.method,
        target_reference: input.reference ?? null,
        target_charged_at: input.chargedAt,
        target_notes: input.notes ?? null,
        target_idempotency_key: input.idempotencyKey,
      });
      throwIfError(error);
      return mapBillingReceipt(data as Record<string, unknown>);
    },
    async setPreinvoiceStatus(projectId, preinvoiceId, status, paymentId) {
      await requireOnline("Actualizar prefactura");
      const { error } = await getSupabaseClient().rpc("admin_set_preinvoice_status", {
        target_project_id: projectId,
        target_preinvoice_id: preinvoiceId,
        target_status: status,
        target_payment_id: paymentId ?? null,
      });
      throwIfError(error);
    },
    async registerReferral(
      projectId,
      referrerUserId,
      referredUserId,
      referralCode,
      isTest = false,
    ) {
      await requireOnline("Registrar referido");
      const { data, error } = await getSupabaseClient().rpc(
        "admin_register_referral_relationship",
        {
          target_project_id: projectId,
          target_referrer_user_id: referrerUserId,
          target_referred_user_id: referredUserId,
          target_referral_code: referralCode ?? null,
          target_is_test: isTest,
        },
      );
      throwIfError(error);
      return String(data);
    },
    async createReferralReward(projectId, relationshipId, paymentId, isTest = false) {
      await requireOnline("Registrar recompensa por referido");
      const { data, error } = await getSupabaseClient().rpc("admin_create_referral_reward", {
        target_project_id: projectId,
        target_relationship_id: relationshipId,
        target_payment_id: paymentId,
        target_is_test: isTest,
      });
      throwIfError(error);
      return String(data);
    },
    async deleteTestData(projectId) {
      await requireOnline("Eliminar datos de prueba");
      const { data, error } = await getSupabaseClient().rpc("admin_delete_p0a_test_data", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        preinvoices: Number(row.preinvoices),
        payments: Number(row.payments),
        receipts: Number(row.receipts),
        referralRewards: Number(row.referral_rewards),
        referralRelationships: Number(row.referral_relationships),
      };
    },
  },
  client360: {
    async get(projectId, clientId) {
      const [baseResponse, billingResponse, adoptionResponse] = await Promise.all([
        getSupabaseClient().rpc("admin_get_client_360", {
          target_project_id: projectId,
          target_client_id: clientId,
        }),
        getSupabaseClient().rpc("admin_get_client_360_billing_context", {
          target_project_id: projectId,
          target_client_id: clientId,
        }),
        getSupabaseClient().rpc("admin_get_client_adoption", {
          target_project_id: projectId,
          target_client_id: clientId,
        }),
      ]);

      throwIfError(baseResponse.error);
      throwIfError(billingResponse.error);
      throwIfError(adoptionResponse.error);

      if (!baseResponse.data) {
        throw new Error("No se encontró el cliente en este proyecto.");
      }

      const merged = {
        ...(baseResponse.data as Record<string, unknown>),
      };

      const billingContext = billingResponse.data as Record<string, unknown> | null;

      if (billingContext) {
        merged.last_payment = billingContext.last_payment ?? null;
        merged.billing = billingContext.billing ?? null;

        const existingActivity = ((merged.activity ?? []) as Array<Record<string, unknown>>).filter(
          (row) => !["preinvoice", "payment", "document"].includes(String(row.type)),
        );

        const billingActivity = (billingContext.activity ?? []) as Array<Record<string, unknown>>;

        merged.activity = [...existingActivity, ...billingActivity].sort(
          (left, right) =>
            new Date(String(right.occurred_at)).getTime() -
            new Date(String(left.occurred_at)).getTime(),
        );
      }

      merged.adoption = adoptionResponse.data ?? null;

      return mapClient360(merged);
    },
  },
  referrals: {
    async clientSummary(projectId, clientId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_client_referral_summary", {
        target_project_id: projectId,
        target_client_id: clientId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      const referredBy = row.referred_by as Record<string, unknown> | null;
      return {
        code: String(row.code),
        link: row.link ? String(row.link) : null,
        canLinkReferrer: Boolean(row.can_link_referrer),
        referredBy: referredBy
          ? {
              relationshipId: String(referredBy.relationship_id),
              userId: String(referredBy.user_id),
              name: String(referredBy.name),
              code: referredBy.code ? String(referredBy.code) : null,
              createdAt: String(referredBy.created_at),
            }
          : null,
        referredCount: Number(row.referred_count),
        earnedRewards: Number(row.earned_rewards),
        appliedRewards: Number(row.applied_rewards),
        pendingDays: Number(row.pending_days),
        appliedDays: Number(row.applied_days),
      };
    },
    async linkReferrer(projectId, clientId, code) {
      await requireOnline("Vincular referidor");
      const { data, error } = await getSupabaseClient().rpc("admin_link_client_referrer_code", {
        target_project_id: projectId,
        target_client_id: clientId,
        target_code: code,
      });
      throwIfError(error);
      return String(data);
    },
    async overview(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_referral_overview", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        relationships: Number(row.relationships),
        converted: Number(row.converted),
        appliedRewards: Number(row.applied_rewards),
        deliveredDays: Number(row.delivered_days),
        rows: ((row.rows ?? []) as Array<Record<string, unknown>>).map((item) => ({
          relationshipId: String(item.relationship_id),
          referrerName: String(item.referrer_name),
          referredName: String(item.referred_name),
          code: item.code ? String(item.code) : null,
          status: item.status as "pending" | "earned" | "applied" | "reverted",
          days: item.days == null ? null : Number(item.days),
          createdAt: String(item.created_at),
        })),
      };
    },
    async listCampaigns(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_referral_campaigns", {
        target_project_id: projectId,
      });
      throwIfError(error);
      return (Array.isArray(data) ? data : []).map((row): ReferralCampaign => {
        const campaign = row as Record<string, unknown>;
        return {
          id: String(campaign.id),
          name: String(campaign.name),
          status: campaign.status as ReferralCampaign["status"],
          qualificationMode: campaign.qualification_mode as ReferralCampaign["qualificationMode"],
          rewardDays: Number(campaign.reward_days),
          startsAt: String(campaign.starts_at),
          endsAt: campaign.ends_at ? String(campaign.ends_at) : null,
          createdAt: String(campaign.created_at),
        };
      });
    },
    async startCampaign(projectId, input) {
      await requireOnline("Iniciar campaña de referidos");
      const { data, error } = await getSupabaseClient().rpc("admin_start_referral_campaign", {
        target_project_id: projectId,
        target_name: input.name,
        target_qualification_mode: input.qualificationMode,
        target_reward_days: input.rewardDays,
      });
      throwIfError(error);
      return String(data);
    },
  },
  communications: {
    async audience(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_mobile_push_audience", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        projectId: String(row.project_id),
        eligibleAndroidUsers: Number(row.eligible_android_users),
        enabledAndroidTokens: Number(row.enabled_android_tokens),
      } satisfies MobilePushAudience;
    },
    async send(projectId, input) {
      await requireOnline("Enviar comunicado móvil");
      const { data, error } = await getSupabaseClient().rpc("admin_send_mobile_announcement", {
        target_project_id: projectId,
        target_category: input.category,
        target_title: input.title,
        target_body: input.body,
        target_release_version: input.releaseVersion ?? null,
        target_action_url: input.actionUrl ?? null,
      });
      throwIfError(error);
      const row = data as Record<string, unknown>;
      return {
        ok: Boolean(row.ok),
        broadcastId: String(row.broadcast_id),
        kind: String(row.kind),
        targetPlatform: "android",
        queuedUsers: Number(row.queued_users),
      } satisfies MobileAnnouncementResult;
    },
  },
  marketplace: {
    async overview(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_marketplace_overview", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const r = (data as Record<string, unknown>[])[0] ?? {};
      return {
        driversTotal: Number(r.drivers_total),
        driversActive: Number(r.drivers_active),
        driversSuspended: Number(r.drivers_suspended),
        driversTrialActive: Number(r.drivers_trial_active),
        driversPostTrialActive: Number(r.drivers_post_trial_active),
        jobsPublished: Number(r.jobs_published),
        jobsActive: Number(r.jobs_active),
        jobsIncidentOpen: Number(r.jobs_incident_open),
        jobsIncidentResolved: Number(r.jobs_incident_resolved),
        pendingTopups: r.pending_topups == null ? null : Number(r.pending_topups),
      } satisfies MarketplaceOverview;
    },
    async listDrivers(projectId, page = {}) {
      const limit = page.limit ?? 25;
      const { data, error } = await getSupabaseClient().rpc("admin_list_marketplace_drivers", {
        target_project_id: projectId,
        target_limit: limit,
        target_before_created_at: page.cursor?.at ?? null,
        target_before_user_id: page.cursor?.id ?? null,
      });
      throwIfError(error);
      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (r) =>
          ({
            userId: String(r.user_id),
            displayName: String(r.display_name),
            phone: r.phone ? String(r.phone) : null,
            status: String(r.status),
            activatedAt: r.activated_at ? String(r.activated_at) : null,
            suspendedAt: r.suspended_at ? String(r.suspended_at) : null,
            suspensionReason: r.suspension_reason ? String(r.suspension_reason) : null,
            createdAt: String(r.created_at),
            trialStartedAt: r.trial_started_at ? String(r.trial_started_at) : null,
            trialEndsAt: r.trial_ends_at ? String(r.trial_ends_at) : null,
            trialActive: Boolean(r.trial_active),
            initialDepositConfirmed: Boolean(r.initial_deposit_confirmed),
            vehicleId: r.vehicle_id ? String(r.vehicle_id) : null,
            vehicleName: r.vehicle_name ? String(r.vehicle_name) : null,
            vehicleStatus: r.vehicle_status ? String(r.vehicle_status) : null,
            vehicleCategoryCode: r.vehicle_category_code ? String(r.vehicle_category_code) : null,
            vehiclePropulsionCode: r.vehicle_propulsion_code
              ? String(r.vehicle_propulsion_code)
              : null,
            vehicleBrand: r.vehicle_brand ? String(r.vehicle_brand) : null,
            vehicleModel: r.vehicle_model ? String(r.vehicle_model) : null,
            isActiveAssignment:
              r.is_active_assignment == null ? null : Boolean(r.is_active_assignment),
            isAvailable: r.is_available == null ? null : Boolean(r.is_available),
            services: Array.isArray(r.services) ? r.services.map(String) : [],
            walletTotalBalance:
              r.wallet_total_balance == null ? null : Number(r.wallet_total_balance),
            walletReservedBalance:
              r.wallet_reserved_balance == null ? null : Number(r.wallet_reserved_balance),
            walletAvailableBalance:
              r.wallet_available_balance == null ? null : Number(r.wallet_available_balance),
          }) satisfies MarketplaceDriver,
      );
      const last = items.at(-1);
      return {
        items,
        nextCursor: items.length === limit && last ? { at: last.createdAt, id: last.userId } : null,
      };
    },
    async getDriver360(projectId, driverUserId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_driver_360",
        {
          target_project_id: projectId,
          target_driver_user_id: driverUserId,
        },
      );
      throwIfError(error);

      const root = (data ?? {}) as Record<string, unknown>;
      const account = root.account as Record<string, unknown> | null;
      const driver = (root.driver ?? {}) as Record<string, unknown>;
      const promotion = root.promotion as Record<string, unknown> | null;
      const jobsSummary = (root.jobs_summary ?? {}) as Record<string, unknown>;
      const referral = (root.referral ?? {}) as Record<string, unknown>;
      const ratings = (root.ratings ?? {}) as Record<string, unknown>;
      // Los vehiculos con baja logica permanecen en Supabase, pero no en la ficha 360.
      const vehicles = Array.isArray(root.vehicles)
        ? (root.vehicles as Record<string, unknown>[]).filter((row) => {
            const vehicle = (row.vehicle ?? {}) as Record<string, unknown>;
            return vehicle.deleted_at == null;
          })
        : [];

      return {
        account: account
          ? {
              id: String(account.id),
              displayName: String(account.display_name ?? ""),
              phone: account.phone ? String(account.phone) : null,
              email: account.email ? String(account.email) : null,
              createdAt: String(account.created_at),
            }
          : null,
        driver: {
          status: String(driver.status ?? ""),
          createdAt: String(driver.created_at ?? ""),
          activatedAt: driver.activated_at ? String(driver.activated_at) : null,
          suspendedAt: driver.suspended_at ? String(driver.suspended_at) : null,
          suspensionReason: driver.suspension_reason ? String(driver.suspension_reason) : null,
        },
        vehicles: vehicles.map((row) => {
          const vehicle = (row.vehicle ?? {}) as Record<string, unknown>;
          const assignment = row.assignment as Record<string, unknown> | null;
          const services = Array.isArray(row.services)
            ? (row.services as Record<string, unknown>[])
            : [];

          return {
            vehicle: {
              id: String(vehicle.id ?? ""),
              name: String(vehicle.name ?? ""),
              brand: vehicle.brand ? String(vehicle.brand) : null,
              model: vehicle.model ? String(vehicle.model) : null,
              year: vehicle.year == null ? null : Number(vehicle.year),
              categoryCode: vehicle.category_code ? String(vehicle.category_code) : null,
              propulsionCode: vehicle.propulsion_code ? String(vehicle.propulsion_code) : null,
              registration: vehicle.registration ? String(vehicle.registration) : null,
              marketplaceStatus: vehicle.marketplace_status
                ? String(vehicle.marketplace_status)
                : null,
            },
            assignment: assignment
              ? {
                  isActive: Boolean(assignment.is_active),
                  isAvailable: Boolean(assignment.is_available),
                  acceptingJobs: Boolean(assignment.accepting_jobs),
                }
              : null,
            services: services
              .filter((service) => service.enabled !== false)
              .map((service) => String(service.service_code ?? ""))
              .filter(Boolean),
          };
        }),
        promotion: promotion
          ? {
              startedAt: String(promotion.started_at),
              endsAt: String(promotion.ends_at),
              durationDaysSnapshot: Number(promotion.duration_days_snapshot ?? 0),
              ruleVersionSnapshot: Number(promotion.rule_version_snapshot ?? 0),
            }
          : null,
        jobsSummary: {
          total: Number(jobsSummary.total ?? 0),
          completedOrSettled: Number(jobsSummary.completed_or_settled ?? 0),
          active: Number(jobsSummary.active ?? 0),
        },
        referral: {
          code: referral.code ? String(referral.code) : null,
          referredCount: Number(referral.referred_count ?? 0),
          rewardedCount: Number(referral.rewarded_count ?? 0),
        },
        ratings: {
          count: Number(ratings.count ?? 0),
          average: Number(ratings.average ?? 0),
        },
        incidents: Number(root.incidents ?? 0),
      } satisfies MarketplaceDriver360;
    },
    async getDriverRecord(projectId, driverUserId, page = {}) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_marketplace_driver_record", {
        target_project_id: projectId,
        target_driver_user_id: driverUserId,
        target_limit: page.limit ?? 10,
        target_before_created_at: page.cursor?.at ?? null,
        target_before_job_id: page.cursor?.id ?? null,
      });
      throwIfError(error);
      const root = (data ?? {}) as Record<string, unknown>;
      const summary = (root.summary ?? {}) as Record<string, unknown>;
      const rows = Array.isArray(root.items) ? root.items as Record<string, unknown>[] : [];
      const cursor = root.next_cursor as Record<string, unknown> | null;
      return {
        summary: {
          services: Number(summary.services ?? 0),
          completed: Number(summary.completed ?? 0),
          active: Number(summary.active ?? 0),
          incidents: Number(summary.incidents ?? 0),
          cancelled: Number(summary.cancelled ?? 0),
          testServices: Number(summary.test_services ?? 0),
          ratingCount: Number(summary.rating_count ?? 0),
          ratingAverage: summary.rating_average == null ? null : Number(summary.rating_average),
        },
        items: rows.map((item) => ({
          jobId: String(item.job_id),
          createdAt: String(item.created_at),
          status: String(item.status),
          serviceCode: String(item.service_code),
          finalPrice: Number(item.final_price ?? 0),
          currency: String(item.currency ?? "CUP"),
          isTest: Boolean(item.is_test),
          originText: item.origin_text ? String(item.origin_text) : null,
          destinationText: item.destination_text ? String(item.destination_text) : null,
          ratingStars: item.rating_stars == null ? null : Number(item.rating_stars),
        })),
        nextCursor: cursor?.at && cursor?.id
          ? { at: String(cursor.at), id: String(cursor.id) } : null,
      } satisfies MarketplaceDriverRecordPage;
    },
    async getDriverFinancial360(projectId, driverUserId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_driver_financial_360",
        {
          target_project_id: projectId,
          target_driver_user_id: driverUserId,
        },
      );
      throwIfError(error);

      const root = (data ?? {}) as Record<string, unknown>;
      const wallet = (root.wallet ?? {}) as Record<string, unknown>;
      const topups = Array.isArray(root.topups)
        ? (root.topups as Record<string, unknown>[])
        : [];
      const documents = Array.isArray(root.documents)
        ? (root.documents as Record<string, unknown>[])
        : [];
      const referralCredits = Array.isArray(root.referral_credits)
        ? (root.referral_credits as Record<string, unknown>[])
        : [];

      return {
        wallet: {
          realBalance: Number(wallet.real_balance ?? 0),
          promotionalBalance: Number(wallet.promotional_balance ?? 0),
          realReservedBalance: Number(wallet.real_reserved_balance ?? 0),
          promotionalReservedBalance: Number(wallet.promotional_reserved_balance ?? 0),
          realAvailableBalance: Number(wallet.real_available_balance ?? 0),
          promotionalAvailableBalance: Number(wallet.promotional_available_balance ?? 0),
        },
        topups: topups.map((row) => ({
          id: String(row.id),
          amount: Number(row.amount ?? 0),
          currency: String(row.currency ?? "CUP"),
          status: String(row.status ?? ""),
          method: String(row.method ?? ""),
          reference: row.reference ? String(row.reference) : null,
          requestedAt: String(row.requested_at ?? ""),
          confirmedAt: row.confirmed_at ? String(row.confirmed_at) : null,
          rejectedAt: row.rejected_at ? String(row.rejected_at) : null,
        })),
        documents: documents.map((row) => ({
          id: String(row.id),
          documentType: String(row.document_type ?? ""),
          documentNumber: String(row.document_number ?? ""),
          amount: Number(row.amount ?? 0),
          currency: String(row.currency ?? "CUP"),
          concept: String(row.concept ?? ""),
          issuedAt: String(row.issued_at ?? ""),
        })),
        referralCredits: referralCredits.map((row) => ({
          id: String(row.id),
          amount: Number(row.reward_amount_snapshot ?? 0),
          currency: String(row.reward_currency_snapshot ?? "CUP"),
          qualifiedAt: String(row.qualified_at ?? ""),
        })),
        refunds: Array.isArray(root.refunds) ? (root.refunds as Record<string, unknown>[]).map(row => ({
          id: String(row.id), topupId: String(row.topup_id), amount: Number(row.amount), currency: String(row.currency ?? "CUP"),
          status: String(row.status), reason: String(row.reason ?? ""), createdAt: String(row.created_at ?? ""),
          paidAt: row.paid_at ? String(row.paid_at) : null, paymentReference: row.payment_reference ? String(row.payment_reference) : null,
          ledgerTransactionId: row.ledger_transaction_id ? String(row.ledger_transaction_id) : null,
          realBefore: row.real_before == null ? null : Number(row.real_before),
          realAfter: row.real_after == null ? null : Number(row.real_after),
          promotionalAfter: row.promotional_after == null ? null : Number(row.promotional_after),
          netAfter: row.net_after == null ? null : Number(row.net_after),
        })) : undefined,
        commissionTotal: Number(root.commission_total ?? 0),
      } satisfies MarketplaceDriverFinancial360;
    },
    async listJobs(projectId, filters = {}) {
      const limit = filters.limit ?? 25;
      const { data, error } = await getSupabaseClient().rpc("admin_list_marketplace_jobs", {
        target_project_id: projectId,
        target_status: filters.status ?? null,
        target_service_code: filters.serviceCode ?? null,
        target_limit: limit,
        target_before_created_at: filters.cursor?.at ?? null,
        target_before_job_id: filters.cursor?.id ?? null,
      });
      throwIfError(error);
      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (r) =>
          ({
            jobId: String(r.job_id),
            status: String(r.status),
            serviceCode: String(r.service_code),
            originText: String(r.origin_text),
            destinationText: String(r.destination_text),
            scheduledFor: r.scheduled_for ? String(r.scheduled_for) : null,
            finalPrice: Number(r.final_price),
            currency: String(r.currency),
            publishedAt: r.published_at ? String(r.published_at) : null,
            expiresAt: r.expires_at ? String(r.expires_at) : null,
            customerDisplayName: r.customer_display_name ? String(r.customer_display_name) : null,
            customerWhatsappPhone: r.customer_whatsapp_phone
              ? String(r.customer_whatsapp_phone)
              : null,
            driverUserId: r.driver_user_id ? String(r.driver_user_id) : null,
            driverDisplayName: r.driver_display_name ? String(r.driver_display_name) : null,
            driverPhone: r.driver_phone ? String(r.driver_phone) : null,
            vehicleId: r.vehicle_id ? String(r.vehicle_id) : null,
            vehicleName: r.vehicle_name ? String(r.vehicle_name) : null,
            billingMode: r.billing_mode ? String(r.billing_mode) : null,
            commissionAmountSnapshot:
              r.commission_amount_snapshot == null ? null : Number(r.commission_amount_snapshot),
            reservationStatus: r.reservation_status ? String(r.reservation_status) : null,
            incidentFromStatus: r.incident_from_status ? String(r.incident_from_status) : null,
            incidentOpenedAt: r.incident_opened_at ? String(r.incident_opened_at) : null,
            incidentReason: r.incident_reason ? String(r.incident_reason) : null,
            createdAt: String(r.created_at),
            isTest: Boolean(r.is_test),
          }) satisfies MarketplaceJob,
      );
      const last = items.at(-1);
      return {
        items,
        nextCursor: items.length === limit && last ? { at: last.createdAt, id: last.jobId } : null,
      };
    },
    async getJobDetail(projectId, jobId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_marketplace_job_detail", {
        target_project_id: projectId,
        target_job_id: jobId,
      });
      throwIfError(error);
      const r = data as Record<string, unknown>;
      return {
        job: (r.job ?? {}) as Record<string, unknown>,
        serviceRequest: (r.service_request ?? {}) as Record<string, unknown>,
        assignment: r.assignment as Record<string, unknown> | null,
        timeline: (r.timeline ?? []) as Record<string, unknown>[],
        customer: r.customer as Record<string, unknown> | null,
        financial: r.financial as Record<string, unknown> | null,
        incidentResolution: r.incident_resolution as Record<string, unknown> | null,
      } satisfies MarketplaceJobDetail;
    },
    async listCustomers(projectId, filters = {}) {
      const limit = filters.limit ?? 25;
      const sort = filters.sort ?? "points_desc";

      const { data, error } = await getSupabaseClient().rpc(
        "admin_list_marketplace_customers_v2",
        {
          target_project_id: projectId,
          target_search: filters.search?.trim() || null,
          target_sort: sort,
          target_limit: limit,
          target_before_created_at:
            sort === "recent" ? filters.cursor?.at ?? null : null,
          target_before_points:
            sort === "points_desc" ? filters.cursor?.score ?? null : null,
          target_before_customer_id: filters.cursor?.id ?? null,
        },
      );

      throwIfError(error);

      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (r) =>
          ({
            customerId: String(r.customer_id),
            displayName: String(r.display_name),
            whatsappPhone: String(r.whatsapp_phone),
            createdAt: String(r.created_at),
            jobsTotal: Number(r.jobs_total),
            jobsActive: Number(r.jobs_active),
            jobsSettled: Number(r.jobs_settled),
            lastJobAt: r.last_job_at ? String(r.last_job_at) : null,
            distanceKm: Number(r.distance_km ?? 0),
            points: Number(r.points ?? 0),
          }) satisfies MarketplaceCustomer,
      );

      const last = items.at(-1);

      return {
        items,
        nextCursor:
          items.length === limit && last
            ? {
                at: last.createdAt,
                id: last.customerId,
                score: sort === "points_desc" ? last.points : undefined,
              }
            : null,
      };
    },
    async getCustomer360(projectId, customerId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_customer_360",
        {
          target_project_id: projectId,
          target_customer_id: customerId,
        },
      );
      throwIfError(error);

      const root = (data ?? {}) as Record<string, unknown>;
      const customer = (root.customer ?? {}) as Record<string, unknown>;
      const summary = (root.summary ?? {}) as Record<string, unknown>;
      const ratings = (root.ratings ?? {}) as Record<string, unknown>;
      const modalities = Array.isArray(root.modalities)
        ? (root.modalities as Record<string, unknown>[])
        : [];

      return {
        customer: {
          id: String(customer.id),
          displayName: String(customer.display_name ?? ""),
          whatsappPhone: String(customer.whatsapp_phone ?? ""),
          email: customer.email ? String(customer.email) : null,
          createdAt: String(customer.created_at),
          updatedAt: String(customer.updated_at),
        },
        summary: {
          requestsTotal: Number(summary.requests_total ?? 0),
          tripsCompleted: Number(summary.trips_completed ?? 0),
          cancellations: Number(summary.cancellations ?? 0),
          distanceKm: Number(summary.distance_km ?? 0),
          totalSpent: Number(summary.total_spent ?? 0),
          currency: String(summary.currency ?? "CUP"),
          averageTicket: Number(summary.average_ticket ?? 0),
          lastServiceAt: summary.last_service_at ? String(summary.last_service_at) : null,
        },
        ratings: {
          givenCount: Number(ratings.given_count ?? 0),
          averageGiven: Number(ratings.average_given ?? 0),
        },
        modalities: modalities.map((row) => ({
          serviceCode: String(row.service_code ?? ""),
          vehicleCategoryCode: row.vehicle_category_code
            ? String(row.vehicle_category_code)
            : null,
          tripsCompleted: Number(row.trips_completed ?? 0),
          distanceKm: Number(row.distance_km ?? 0),
          totalSpent: Number(row.total_spent ?? 0),
        })),
      } satisfies MarketplaceCustomer360;
    },
    async listCustomerHistory(projectId, customerId, page = {}) {
      const limit = page.limit ?? 25;
      const { data, error } = await getSupabaseClient().rpc(
        "admin_list_marketplace_customer_history",
        {
          target_project_id: projectId,
          target_customer_id: customerId,
          target_limit: limit,
          target_before_created_at: page.cursor?.at ?? null,
          target_before_job_id: page.cursor?.id ?? null,
        },
      );
      throwIfError(error);

      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (row) =>
          ({
            jobId: String(row.job_id),
            serviceCode: String(row.service_code),
            vehicleCategoryCode: row.vehicle_category_code
              ? String(row.vehicle_category_code)
              : null,
            status: String(row.status),
            originText: String(row.origin_text),
            destinationText: String(row.destination_text),
            scheduledFor: row.scheduled_for ? String(row.scheduled_for) : null,
            finalPrice: Number(row.final_price),
            currency: String(row.currency),
            distanceKm: row.distance_km == null ? null : Number(row.distance_km),
            driverUserId: row.driver_user_id ? String(row.driver_user_id) : null,
            driverDisplayName: row.driver_display_name
              ? String(row.driver_display_name)
              : null,
            ratingStars: row.rating_stars == null ? null : Number(row.rating_stars),
            ratingComment: row.rating_comment ? String(row.rating_comment) : null,
            createdAt: String(row.created_at),
            updatedAt: String(row.updated_at),
          }) satisfies MarketplaceCustomerHistoryItem,
      );

      const last = items.at(-1);

      return {
        items,
        nextCursor:
          items.length === limit && last
            ? { at: last.createdAt, id: last.jobId }
            : null,
      };
    },
    async listTopups(projectId, filters = {}) {
      const limit = filters.limit ?? 25;
      const { data, error } = await getSupabaseClient().rpc("admin_list_marketplace_topups", {
        target_project_id: projectId,
        target_status: filters.status ?? null,
        target_limit: limit,
        target_before_requested_at: filters.cursor?.at ?? null,
        target_before_topup_id: filters.cursor?.id ?? null,
      });
      throwIfError(error);
      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (r) =>
          ({
            topupId: String(r.topup_id),
            userId: String(r.user_id),
            driverDisplayName: String(r.driver_display_name),
            driverPhone: r.driver_phone ? String(r.driver_phone) : null,
            amount: Number(r.amount),
            currency: String(r.currency),
            status: String(r.status),
            method: String(r.method),
            reference: r.reference ? String(r.reference) : null,
            notes: r.notes ? String(r.notes) : null,
            wasInitialCandidate: Boolean(r.was_initial_candidate),
            initialMinimumSnapshot:
              r.initial_minimum_snapshot == null ? null : Number(r.initial_minimum_snapshot),
            requestedAt: String(r.requested_at),
            confirmedAt: r.confirmed_at ? String(r.confirmed_at) : null,
            confirmedBy: r.confirmed_by ? String(r.confirmed_by) : null,
            rejectedAt: r.rejected_at ? String(r.rejected_at) : null,
            rejectionReason: r.rejection_reason ? String(r.rejection_reason) : null,
          }) satisfies MarketplaceTopup,
      );
      const last = items.at(-1);
      return {
        items,
        nextCursor:
          items.length === limit && last ? { at: last.requestedAt, id: last.topupId } : null,
      };
    },
    async listPaymentMethods(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_list_marketplace_payment_methods",
        { target_project_id: projectId },
      );
      throwIfError(error);

      return ((data ?? []) as Record<string, unknown>[])
        .filter((row) => Boolean(row.active))
        .map(
          (row) =>
            ({
              code: String(row.code),
              name: String(row.name),
              active: Boolean(row.active),
              confirmationMode: String(row.confirmation_mode),
              requiresReference: Boolean(row.requires_reference),
              sortOrder: Number(row.sort_order),
            }) satisfies MarketplacePaymentMethod,
        )
        .sort((a, b) => a.sortOrder - b.sortOrder || a.code.localeCompare(b.code));
    },
    async listFinancialDocuments(projectId, filters = {}) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_list_marketplace_financial_documents",
        {
          target_project_id: projectId,
          target_user_id: filters.userId ?? null,
          target_limit: filters.limit ?? 200,
        },
      );
      throwIfError(error);

      return ((data ?? []) as Record<string, unknown>[]).map(
        (row) =>
          ({
            id: String(row.id),
            userId: String(row.user_id),
            topupId: String(row.topup_id),
            documentType: String(row.document_type),
            documentNumber: String(row.document_number),
            amount: Number(row.amount),
            currency: String(row.currency),
            concept: String(row.concept),
            paymentMethod: String(row.payment_method),
            paymentReference: row.payment_reference
              ? String(row.payment_reference)
              : null,
            correctionOfDocumentId: row.correction_of_document_id
              ? String(row.correction_of_document_id)
              : null,
            issuedAt: String(row.issued_at),
          }) satisfies MarketplaceFinancialDocument,
      );
    },
    async listWallets(projectId, page = {}) {
      const limit = page.limit ?? 25;
      const { data, error } = await getSupabaseClient().rpc(
        "admin_list_marketplace_wallet_sources",
        {
          target_project_id: projectId,
          target_limit: limit,
          target_before_updated_at: page.cursor?.at ?? null,
          target_before_user_id: page.cursor?.id ?? null,
        },
      );
      throwIfError(error);
      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (r) =>
          ({
            userId: String(r.user_id),
            driverDisplayName: String(r.driver_display_name),
            driverPhone: r.driver_phone ? String(r.driver_phone) : null,
            currency: String(r.currency),
            totalBalance: Number(r.total_balance),
            reservedBalance: Number(r.reserved_balance),
            availableBalance: Number(r.available_balance),
            initialDepositConfirmed: Boolean(r.initial_deposit_confirmed),
            initialDepositConfirmedAt: r.initial_deposit_confirmed_at
              ? String(r.initial_deposit_confirmed_at)
              : null,
            initialDepositAmount:
              r.initial_deposit_amount == null ? null : Number(r.initial_deposit_amount),
            initialMinimumSnapshot:
              r.initial_minimum_snapshot == null ? null : Number(r.initial_minimum_snapshot),
            updatedAt: String(r.updated_at),
            realBalance: Number(r.real_balance),
            promotionalBalance: Number(r.promotional_balance),
            realReservedBalance: Number(r.real_reserved_balance),
            promotionalReservedBalance: Number(r.promotional_reserved_balance),
            realAvailableBalance: Number(r.real_available_balance),
            promotionalAvailableBalance: Number(r.promotional_available_balance),
          }) satisfies MarketplaceWallet,
      );
      const last = items.at(-1);
      return {
        items,
        nextCursor: items.length === limit && last ? { at: last.updatedAt, id: last.userId } : null,
      };
    },
    async financialSettings(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_financial_settings",
        { target_project_id: projectId },
      );
      throwIfError(error);
      const r = (data as Record<string, unknown>[])[0] ?? {};
      return {
        walletCurrency: String(r.wallet_currency),
        initialMinimumDeposit: Number(r.initial_minimum_deposit),
        commissionRate: Number(r.commission_rate),
        updatedAt: String(r.updated_at),
        updatedBy: r.updated_by ? String(r.updated_by) : null,
      } satisfies MarketplaceFinancialSettings;
    },
    async commercialSettings(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_commercial_settings",
        { target_project_id: projectId },
      );
      throwIfError(error);
      const r = (data as Record<string, unknown>[] | null)?.[0] ?? {};
      return {
        walletCurrency: String(r.wallet_currency ?? "CUP"),
        promotionDurationDays: Number(r.promotion_duration_days),
        promotionRuleVersion: Number(r.promotion_rule_version),
        commissionRate: Number(r.commission_rate),
        updatedAt: String(r.updated_at ?? ""),
        updatedBy: r.updated_by ? String(r.updated_by) : null,
      } satisfies MarketplaceCommercialSettings;
    },
    async dispatchSettings(projectId) {
      const { data, error } =
        await getSupabaseClient().rpc(
          "admin_get_marketplace_dispatch_settings",
          {
            target_project_id: projectId,
          },
        );

      throwIfError(error);

      const r =
        (
          data as
            | Record<string, unknown>[]
            | null
        )?.[0] ?? {};

      return {
        enabled:
          Boolean(r.enabled),

        radiusSearchEnabled:
          r.radius_search_enabled == null
            ? true
            : Boolean(
                r.radius_search_enabled,
              ),

        radius1Enabled:
          r.radius_1_enabled == null
            ? true
            : Boolean(
                r.radius_1_enabled,
              ),

        radius1Km:
          Number(r.radius_1_km ?? 1),

        radius2Enabled:
          r.radius_2_enabled == null
            ? true
            : Boolean(
                r.radius_2_enabled,
              ),

        radius2Km:
          Number(r.radius_2_km ?? 2),

        radius3Enabled:
          r.radius_3_enabled == null
            ? true
            : Boolean(
                r.radius_3_enabled,
              ),

        radius3Km:
          Number(r.radius_3_km ?? 3),

        expansionEnabled:
          r.expansion_enabled == null
            ? true
            : Boolean(
                r.expansion_enabled,
              ),

        expansionSeconds:
          Number(
            r.expansion_seconds ?? 30,
          ),

        ratingPriorityEnabled:
          r.rating_priority_enabled == null
            ? true
            : Boolean(
                r.rating_priority_enabled,
              ),

        preferredMinRatingEnabled:
          r.preferred_min_rating_enabled == null
            ? true
            : Boolean(
                r.preferred_min_rating_enabled,
              ),

        preferredMinRating:
          Number(
            r.preferred_min_rating ?? 4,
          ),

        minimumRatingCountEnabled:
          r.minimum_rating_count_enabled == null
            ? true
            : Boolean(
                r.minimum_rating_count_enabled,
              ),

        minimumRatingCount:
          Number(
            r.minimum_rating_count ?? 5,
          ),

        allowBelowPreferred:
          r.allow_below_preferred == null
            ? true
            : Boolean(
                r.allow_below_preferred,
              ),

        allowOutsideMaxRadius:
          Boolean(
            r.allow_outside_max_radius,
          ),

        applyToTestJobs:
          Boolean(
            r.apply_to_test_jobs,
          ),

        tieBreaker:
          r.tie_breaker ===
          "distance_then_rating"
            ? "distance_then_rating"
            : "rating_then_distance",

        updatedAt:
          r.updated_at
            ? String(r.updated_at)
            : null,

        updatedBy:
          r.updated_by
            ? String(r.updated_by)
            : null,
      } satisfies MarketplaceDispatchSettings;
    },

    async updateDispatchSettings(
      projectId,
      input,
    ) {
      await requireOnline(
        "Actualizar búsqueda de conductores",
      );

      const { data, error } =
        await getSupabaseClient().rpc(
          "admin_set_marketplace_dispatch_settings",
          {
            target_project_id:
              projectId,

            target_enabled:
              input.enabled,

            target_radius_search_enabled:
              input.radiusSearchEnabled,

            target_radius_1_enabled:
              input.radius1Enabled,

            target_radius_1_km:
              input.radius1Km,

            target_radius_2_enabled:
              input.radius2Enabled,

            target_radius_2_km:
              input.radius2Km,

            target_radius_3_enabled:
              input.radius3Enabled,

            target_radius_3_km:
              input.radius3Km,

            target_expansion_enabled:
              input.expansionEnabled,

            target_expansion_seconds:
              input.expansionSeconds,

            target_rating_priority_enabled:
              input.ratingPriorityEnabled,

            target_preferred_min_rating_enabled:
              input.preferredMinRatingEnabled,

            target_preferred_min_rating:
              input.preferredMinRating,

            target_minimum_rating_count_enabled:
              input.minimumRatingCountEnabled,

            target_minimum_rating_count:
              input.minimumRatingCount,

            target_allow_below_preferred:
              input.allowBelowPreferred,

            target_allow_outside_max_radius:
              input.allowOutsideMaxRadius,

            target_apply_to_test_jobs:
              input.applyToTestJobs,

            target_tie_breaker:
              input.tieBreaker,
          },
        );

      throwIfError(error);

      const r =
        (
          data as
            | Record<string, unknown>[]
            | null
        )?.[0] ?? {};

      return {
        enabled:
          Boolean(r.enabled),

        radiusSearchEnabled:
          Boolean(
            r.radius_search_enabled,
          ),

        radius1Enabled:
          Boolean(
            r.radius_1_enabled,
          ),

        radius1Km:
          Number(r.radius_1_km),

        radius2Enabled:
          Boolean(
            r.radius_2_enabled,
          ),

        radius2Km:
          Number(r.radius_2_km),

        radius3Enabled:
          Boolean(
            r.radius_3_enabled,
          ),

        radius3Km:
          Number(r.radius_3_km),

        expansionEnabled:
          Boolean(
            r.expansion_enabled,
          ),

        expansionSeconds:
          Number(
            r.expansion_seconds,
          ),

        ratingPriorityEnabled:
          Boolean(
            r.rating_priority_enabled,
          ),

        preferredMinRatingEnabled:
          Boolean(
            r.preferred_min_rating_enabled,
          ),

        preferredMinRating:
          Number(
            r.preferred_min_rating,
          ),

        minimumRatingCountEnabled:
          Boolean(
            r.minimum_rating_count_enabled,
          ),

        minimumRatingCount:
          Number(
            r.minimum_rating_count,
          ),

        allowBelowPreferred:
          Boolean(
            r.allow_below_preferred,
          ),

        allowOutsideMaxRadius:
          Boolean(
            r.allow_outside_max_radius,
          ),

        applyToTestJobs:
          Boolean(
            r.apply_to_test_jobs,
          ),

        tieBreaker:
          r.tie_breaker ===
          "distance_then_rating"
            ? "distance_then_rating"
            : "rating_then_distance",

        updatedAt:
          r.updated_at
            ? String(r.updated_at)
            : null,

        updatedBy:
          r.updated_by
            ? String(r.updated_by)
            : null,
      } satisfies MarketplaceDispatchSettings;
    },

    async testMode(projectId) {
      const { data, error } = await getSupabaseClient().rpc("admin_get_marketplace_test_mode", {
        target_project_id: projectId,
      });
      throwIfError(error);
      const r = (data as Record<string, unknown>[] | null)?.[0] ?? {};
      return {
        enabled: Boolean(r.enabled),
        targetDriverUserId: r.target_driver_user_id ? String(r.target_driver_user_id) : null,
        targetDriverDisplayName: r.target_driver_display_name
          ? String(r.target_driver_display_name)
          : null,
        forceWalletCommission: Boolean(r.force_wallet_commission),
        updatedAt: r.updated_at ? String(r.updated_at) : null,
        updatedBy: r.updated_by ? String(r.updated_by) : null,
      } satisfies MarketplaceTestMode;
    },

    async setTestMode(projectId, input) {
      await requireOnline("Actualizar modo de prueba Marketplace");
      const { data, error } = await getSupabaseClient().rpc("admin_set_marketplace_test_mode", {
        target_project_id: projectId,
        target_enabled: input.enabled,
        target_driver_user_id: input.enabled ? input.targetDriverUserId : null,
        target_force_wallet_commission: input.enabled ? input.forceWalletCommission : false,
      });
      throwIfError(error);
      const r = (data as Record<string, unknown>[] | null)?.[0] ?? {};
      return {
        enabled: Boolean(r.enabled),
        targetDriverUserId: r.driver_user_id ? String(r.driver_user_id) : null,
        targetDriverDisplayName: null,
        forceWalletCommission: Boolean(r.force_wallet_commission),
        updatedAt: r.updated_at ? String(r.updated_at) : null,
        updatedBy: null,
      } satisfies MarketplaceTestMode;
    },

    async deleteTestJob(projectId, input) {
      await requireOnline("Eliminar carrera de prueba");
      const { error } = await getSupabaseClient().rpc("admin_delete_marketplace_test_job", {
        target_project_id: projectId,
        target_job_id: input.jobId,
        target_reason: input.reason,
      });
      throwIfError(error);
    },

    async deleteAllTestJobs(projectId, reason) {
      await requireOnline("Eliminar carreras de prueba");
      const { data, error } = await getSupabaseClient().rpc(
        "admin_delete_all_marketplace_test_jobs",
        {
          target_project_id: projectId,
          target_reason: reason,
        },
      );
      throwIfError(error);
      return Number(data ?? 0);
    },

    async listIncidents(projectId, filters = {}) {
      const limit = filters.limit ?? 25;
      const { data, error } = await getSupabaseClient().rpc("admin_list_marketplace_incidents", {
        target_project_id: projectId,
        target_resolved: filters.resolved ?? null,
        target_limit: limit,
        target_before_opened_at: filters.cursor?.at ?? null,
        target_before_job_id: filters.cursor?.id ?? null,
      });
      throwIfError(error);
      const items = ((data ?? []) as Record<string, unknown>[]).map(
        (r) =>
          ({
            jobId: String(r.job_id),
            serviceCode: String(r.service_code),
            incidentFromStatus: r.incident_from_status ? String(r.incident_from_status) : null,
            incidentReason: String(r.incident_reason),
            incidentOpenedAt: String(r.incident_opened_at),
            customerDisplayName: r.customer_display_name ? String(r.customer_display_name) : null,
            driverUserId: r.driver_user_id ? String(r.driver_user_id) : null,
            driverDisplayName: r.driver_display_name ? String(r.driver_display_name) : null,
            vehicleId: r.vehicle_id ? String(r.vehicle_id) : null,
            vehicleName: r.vehicle_name ? String(r.vehicle_name) : null,
            billingMode: r.billing_mode ? String(r.billing_mode) : null,
            commissionAmountSnapshot:
              r.commission_amount_snapshot == null ? null : Number(r.commission_amount_snapshot),
            reservationStatus: r.reservation_status ? String(r.reservation_status) : null,
            resolved: Boolean(r.resolved),
            resolution: r.resolution ? String(r.resolution) : null,
            resolutionNote: r.resolution_note ? String(r.resolution_note) : null,
            resolvedAt: r.resolved_at ? String(r.resolved_at) : null,
            resolvedBy: r.resolved_by ? String(r.resolved_by) : null,
          }) satisfies MarketplaceIncident,
      );
      const last = items.at(-1);
      return {
        items,
        nextCursor:
          items.length === limit && last ? { at: last.incidentOpenedAt, id: last.jobId } : null,
      };
    },
    async finishJob(_projectId, input) {
      await requireOnline("Finalizar carrera");

      const { data, error } = await getSupabaseClient().rpc(
        "admin_finish_marketplace_job",
        {
          target_job_id: input.jobId,
          target_reason: input.reason,
          target_idempotency_key: input.idempotencyKey,
        },
      );

      throwIfError(error);

      const result = data as Record<string, unknown> | null;
      if (
        !result ||
        String(result.id ?? "") !== input.jobId ||
        result.status !== "settled"
      ) {
        throw new Error("ADMIN_FINISH_RESPONSE_INVALID");
      }
    },
    async resolveIncident(projectId, input) {
      await requireOnline("Resolver incidencia");
      const { data, error } = await getSupabaseClient().rpc("admin_resolve_marketplace_incident", {
        target_project_id: projectId,
        target_job_id: input.jobId,
        target_resolution: input.resolution,
        target_resolution_note: input.note,
        target_idempotency_key: input.idempotencyKey,
      });
      throwIfError(error);
      const r = data as Record<string, unknown>;
      return {
        resolutionId: String(r.id),
        resolution: String(r.resolution),
        resolvedAt: String(r.resolved_at),
      } satisfies MarketplaceIncidentResolution;
    },
    async setDriverSuspension(projectId, input) {
      await requireOnline("Actualizar conductor");
      const { error } = await getSupabaseClient().rpc("admin_set_marketplace_driver_suspension", {
        target_project_id: projectId,
        target_user_id: input.userId,
        target_suspended: input.suspended,
        target_reason: input.reason ?? null,
      });
      throwIfError(error);
    },
    async createTopup(projectId, input) {
      await requireOnline("Registrar recarga");
      const { error } = await getSupabaseClient().rpc("admin_create_marketplace_topup_request", {
        target_project_id: projectId,
        target_user_id: input.userId,
        target_amount: input.amount,
        target_method: input.method,
        target_reference: input.reference ?? null,
        target_notes: input.notes ?? null,
        target_request_idempotency_key: input.idempotencyKey,
      });
      throwIfError(error);
    },
    async confirmTopup(projectId, topupId, idempotencyKey) {
      await requireOnline("Confirmar recarga");
      const { error } = await getSupabaseClient().rpc("admin_confirm_marketplace_topup", {
        target_project_id: projectId,
        target_topup_id: topupId,
        target_confirmation_idempotency_key: idempotencyKey,
      });
      throwIfError(error);
    },
    async confirmTopupWithReference(projectId, topupId, idempotencyKey, paymentReference) {
      await requireOnline("Confirmar recarga con referencia");
      const { error } = await getSupabaseClient().rpc("admin_confirm_marketplace_topup_with_reference", {
        target_project_id: projectId,
        target_topup_id: topupId,
        target_confirmation_idempotency_key: idempotencyKey,
        target_payment_reference: paymentReference,
      });
      throwIfError(error);
    },
    async rejectTopup(projectId, topupId, reason) {
      await requireOnline("Rechazar recarga");
      const { error } = await getSupabaseClient().rpc("admin_reject_marketplace_topup", {
        target_project_id: projectId,
        target_topup_id: topupId,
        target_rejection_reason: reason,
      });
      throwIfError(error);
    },
    async reverseTopup(projectId, topupId, reason, idempotencyKey) {
      await requireOnline("Anular recarga confirmada");
      if (reason.trim().length < 8 || reason.trim().length > 1000) {
        throw new Error("El motivo de anulación debe tener entre 8 y 1000 caracteres.");
      }
      const { error } = await getSupabaseClient().rpc("admin_reverse_marketplace_topup", {
        target_project_id: projectId,
        target_topup_id: topupId,
        target_reason: reason.trim(),
        target_idempotency_key: idempotencyKey,
      });
      throwIfError(error);
    },
    async updateFinancialSettings(projectId, input) {
      await requireOnline("Actualizar configuración financiera");
      const { error } = await getSupabaseClient().rpc("admin_set_marketplace_financial_settings", {
        target_project_id: projectId,
        target_initial_minimum_deposit: input.initialMinimumDeposit,
        target_commission_rate: input.commissionRate,
      });
      throwIfError(error);
    },
    async updateCommercialSettings(projectId, input) {
      await requireOnline("Actualizar configuración comercial");
      const { error } = await getSupabaseClient().rpc("admin_set_marketplace_commission_only", {
        target_project_id: projectId,
        target_commission_rate: input.commissionRate,
      });
      throwIfError(error);
    },
    async listModalityVisibility(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_list_marketplace_modality_visibility", { target_project_id: projectId });
      throwIfError(error);
      return ((data ?? []) as Record<string, unknown>[]).map((row) => ({
        serviceCode: String(row.service_code),
        vehicleCategoryCode: String(row.vehicle_category_code),
        isPublished: row.is_published === true,
      }));
    },
    async setModalityVisibility(projectId, input) {
      await requireOnline("Cambiar publicaciÃ³n de modalidad");
      const { error } = await getSupabaseClient().rpc(
        "admin_set_marketplace_modality_visibility", {
          target_project_id: projectId,
          target_service_code: input.serviceCode,
          target_vehicle_category_code: input.vehicleCategoryCode,
          target_is_published: input.isPublished,
        });
      throwIfError(error);
    },
    async listPricingTariffs(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_pricing_dashboard",
        { target_project_id: projectId },
      );
      throwIfError(error);
      return (((data as Record<string, unknown>).tariffs ?? []) as Record<string, unknown>[]).map(
        (row) => ({
          serviceCode: String(row.service_code),
          serviceName: String(row.service_code),
          vehicleCategoryCode: String(row.vehicle_category_code),
          basePriceUsd: Number(row.base_price_usd),
          minimumPriceUsd: Number(row.minimum_price_usd),
          perKmPriceUsd: Number(row.per_km_price_usd),
          perExtraPassengerPriceUsd: Number(row.per_extra_passenger_price_usd),
          perStopPriceUsd: Number(row.per_stop_price_usd),
          updatedAt: row.updated_at == null ? null : String(row.updated_at),
        }),
      );
    },
    async savePricingTariff(projectId, input) {
      await requireOnline("Publicar tarifa Marketplace");
      const { error } = await getSupabaseClient().rpc("admin_publish_marketplace_pricing_tariff", {
        target_project_id: projectId,
        target_service_code: input.serviceCode,
        target_vehicle_category_code: input.vehicleCategoryCode,
        target_base_price_usd: input.basePriceUsd,
        target_minimum_price_usd: input.minimumPriceUsd,
        target_per_km_price_usd: input.perKmPriceUsd,
        target_per_extra_passenger_price_usd: input.perExtraPassengerPriceUsd,
        target_per_stop_price_usd: input.perStopPriceUsd,
      });
      throwIfError(error);
    },
    async listPricingAdjustments(projectId) {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_pricing_dashboard",
        { target_project_id: projectId },
      );
      throwIfError(error);
      return (
        ((data as Record<string, unknown>).adjustments ?? []) as Record<string, unknown>[]
      ).map((r) => ({
        code: String(r.code),
        version: Number(r.version),
        name: String(r.name),
        ruleKind: String(r.rule_kind),
        status: String(r.status),
        serviceCode: String(r.service_code),
        vehicleCategoryCodes: Array.isArray(r.vehicle_category_codes)
          ? r.vehicle_category_codes.map(String)
          : [],
        adjustmentType: String(r.adjustment_type),
        adjustmentValue: Number(r.adjustment_value),
        priority: Number(r.priority),
        effectiveFrom: String(r.effective_from),
        effectiveTo: r.effective_to ? String(r.effective_to) : null,
        conditionConfig: (r.condition_config ?? {}) as Record<string, unknown>,
      }));
    },
    async publishPricingAdjustment(projectId, input) {
      await requireOnline("Publicar ajuste Marketplace");
      const { error } = await getSupabaseClient().rpc(
        "admin_publish_marketplace_pricing_adjustment",
        {
          target_project_id: projectId,
          target_code: input.code,
          target_adjustment_value: input.adjustmentValue,
          target_enabled: input.enabled,
        },
      );
      throwIfError(error);
    },
  },
};
