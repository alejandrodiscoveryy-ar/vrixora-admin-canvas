import type { Employee, HistoryEntry, Project } from "@/lib/mock-data";

export type DataProvider = "demo" | "supabase";
export type Currency = "CUP" | "USD" | "EUR";
export type LicenseStatus = "active" | "pending" | "expired" | "suspended" | "revoked";
export type ProjectRole = "owner" | "admin" | "support" | "accounting" | "marketing";
export type ProjectPermission =
  | "project.view"
  | "customers.view"
  | "customers.manage"
  | "licenses.view"
  | "licenses.manage"
  | "plans.view"
  | "plans.manage"
  | "payments.view"
  | "payments.manage"
  | "payments.correct"
  | "members.view"
  | "members.manage"
  | "analytics.view"
  | "settings.view"
  | "settings.manage"
  | "whatsapp_settings.manage"
  | "commercial.view"
  | "commercial.manage"
  | "audit.view"
  | "marketplace.view"
  | "marketplace.map.manage"
  | "marketplace.manage"
  | "marketplace.pricing.manage";

export interface ProjectSettings {
  notifyLicenseExpiry: boolean;
  autoRenewVerifiedPayments: boolean;
  logoUrl: string;
  iconUrl: string;
  primaryColor: string;
  secondaryColor: string;
  whatsapp: string;
  supportEmail: string;
  websiteUrl: string;
  privacyUrl: string;
  termsUrl: string;
  currency: Currency;
  trialDays: number;
  paymentMethods: ServicePayment["method"][];
  minimumVersion: string;
  maintenanceMode: boolean;
  forceUpdate: boolean;
  welcomeMessage: string;
}

export interface WhatsAppSettings {
  projectId: string;
  fallbackNumber: string;
  supportNumber: string;
  paymentNumber: string;
  supportButtonText: string;
  paymentButtonText: string;
  supportTemplate: string;
  paymentTemplate: string;
  supportEnabled: boolean;
  paymentEnabled: boolean;
  version: number;
  updatedAt: string;
}

export interface LicenseType {
  code: string;
  name: string;
  defaultDurationDays: number | null;
  allowsCustomDuration: boolean;
  neverExpires: boolean;
  defaultMaxDevices: number;
  defaultFeatures: Record<string, unknown>;
}

export interface LicensePlan {
  projectId?: string;
  code: string;
  name: string;
  licenseType: string;
  durationDays: number | null;
  price: number;
  currency: Currency;
  maxDevices: number;
  features: Record<string, unknown>;
  description: string | null;
  isActive: boolean;
  isFeatured: boolean;
}

export interface ServiceLicense {
  id: string;
  projectId: string;
  userId: string;
  key: string;
  licenseType: string;
  plan: string;
  status: LicenseStatus;
  durationDays: number | null;
  maxDevices: number;
  features: Record<string, unknown>;
  notes: string | null;
  activatedAt: string | null;
  expiresAt: string | null;
  lastValidation: string | null;
  revokedAt: string | null;
  createdAt: string;
  userEmail: string;
  activeDevices: number;
}

export interface ServiceClient {
  userId: string;
  email: string;
  displayName: string;
  phone: string | null;
  avatarUrl: string | null;
  registeredAt: string;
  licenseId: string | null;
  licenseKey: string | null;
  plan: string | null;
  status: LicenseStatus | null;
  activatedAt: string | null;
  expiresAt: string | null;
  maxDevices: number;
  activeDevices: number;
  lastPaymentAt: string | null;
  lastPaymentAmount: number | null;
  lastPaymentCurrency: Currency | null;
  lastRenewedAt: string | null;
  adoptionScore?: number;
  adoptionLevel?: string;
  usageProfile?: string;
}

export interface LicenseDevice {
  id: string;
  licenseId: string;
  firstSeenAt: string;
  lastSeenAt: string;
  revokedAt: string | null;
}

export interface LicenseAuditEntry {
  id: string;
  licenseId: string;
  action: string;
  detail: string;
  actorId: string;
  actorEmail?: string;
  metadata: Record<string, unknown>;
  createdAt: string;
}

export interface CreateLicenseInput {
  projectId: string;
  email: string;
  licenseType: string;
  plan: string;
  status: LicenseStatus;
  durationDays?: number;
  activatedAt?: string;
  maxDevices?: number;
  features?: Record<string, unknown>;
  notes?: string;
  licenseKey?: string;
}

export interface LicenseValidationResult {
  valid: boolean;
  reason: string;
  licenseId?: string;
  licenseType?: string;
  plan?: string;
  expiresAt?: string | null;
  maxDevices?: number;
  features?: Record<string, unknown>;
}

export interface ServicePayment {
  id: string;
  projectId: string;
  userId: string;
  licenseId?: string;
  amount: number;
  listPrice: number;
  discount: number;
  plan: string;
  currency: Currency;
  method: "card" | "transfer" | "cash" | "paypal" | "other";
  reference: string;
  employeeId: string;
  createdAt: string;
  status: "pending" | "paid" | "cancelled" | "refunded" | "complimentary";
  notes: string | null;
  userEmail?: string;
  licenseKey?: string;
  operatorLabel?: string;
  hasReceipt?: boolean;
  planName?: string;
  preinvoiceId?: string | null;
  isTest?: boolean;
}

export interface UpdatePaymentInput {
  paymentId: string;
  amount: number;
  currency: Currency;
  method: ServicePayment["method"];
  reference: string;
  status: ServicePayment["status"];
  notes?: string;
  adjustmentReason: string;
}

export interface PaymentCancellationPreview {
  paymentId: string;
  status: ServicePayment["status"];
  clientName: string;
  clientEmail: string;
  amount: number;
  currency: Currency;
  planName: string;
  preinvoiceNumber: number | null;
  receiptNumber: string | null;
  licenseKey: string | null;
  currentExpiresAt: string | null;
  licenseEffect: string | null;
  effectDays: number | null;
  generatedReward: { id: string; status: string; days: number } | null;
  appliedReferralRewards: number;
  appliedReferralDays: number;
  licenseCanRevertAutomatically: boolean;
  licenseRequiresReview: boolean;
  alreadyCancelled: boolean;
  result?: "cancelled" | "already_cancelled";
  licenseAction?: string;
}

export interface BillingPreview {
  licenseId: string | null;
  previousPlan: string;
  newPlan: string;
  licenseType: string;
  previousExpiresAt: string | null;
  newStartedAt: string;
  newExpiresAt: string | null;
  durationDays: number | null;
  maxDevices: number;
  price: number;
  currency: Currency;
  applicationRule: "apply_now" | "after_expiry";
  isTrialConversion: boolean;
}

export interface BillingReceipt {
  receiptId: string;
  receiptNumber: string;
  paymentId: string;
  licenseId: string;
  projectId: string;
  projectName: string;
  clientName: string;
  clientEmail: string;
  maskedLicenseKey: string;
  previousPlan: string;
  plan: string;
  planName: string;
  durationDays: number | null;
  listPrice: number;
  amount: number;
  currency: Currency;
  method: ServicePayment["method"];
  reference: string;
  chargedAt: string;
  startedAt: string;
  expiresAt: string | null;
  status: LicenseStatus | "test";
  maxDevices: number;
  operatorEmail: string;
  notes: string | null;
  whatsapp: string | null;
  supportEmail: string | null;
  applicationRule: "apply_now" | "after_expiry";
  identitySnapshot?: DocumentIdentitySnapshot;
  isTest?: boolean;
}

export interface ChargePlanInput {
  licenseId: string;
  plan: string;
  amount: number;
  method: "cash" | "transfer" | "other";
  reference?: string;
  chargedAt: string;
  notes?: string;
  applicationRule: "apply_now" | "after_expiry";
  idempotencyKey: string;
  clientWhatsapp?: string;
  confirmClientWhatsappChange?: boolean;
}

export interface LicenseBillingInput {
  projectId?: string;
  email?: string;
  licenseId?: string;
  plan: string;
  startedAt?: string;
  licenseStatus?: LicenseStatus;
  method: ServicePayment["method"];
  reference: string;
  notes?: string;
  overrideAmount?: number;
  adjustmentReason?: string;
  paymentStatus: ServicePayment["status"];
}

export interface ProjectService {
  list(userId?: string): Promise<Project[]>;
  settings(projectId: string): Promise<ProjectSettings>;
  uploadBrandAsset(projectId: string, kind: "logo" | "favicon", file: File, options?: { iconBackgroundColor?: string }): Promise<string>;
  update(
    projectId: string,
    changes: ProjectSettings & {
      name: string;
      description: string;
    },
  ): Promise<void>;
  whatsappSettings(projectId: string): Promise<WhatsAppSettings>;
  updateWhatsAppSettings(projectId: string, settings: WhatsAppSettings): Promise<WhatsAppSettings>;
}

export interface ProjectMemberService {
  list(projectId: string): Promise<Employee[]>;
  permissions(projectId: string): Promise<ProjectPermission[]>;
  add(projectId: string, email: string, role: Exclude<ProjectRole, "owner">): Promise<void>;
  remove(projectId: string, userId: string): Promise<void>;
}

export interface LicenseService {
  listClients(projectId: string): Promise<ServiceClient[]>;
  setClientStatus(
    projectId: string,
    userId: string,
    status: LicenseStatus,
    reason?: string,
  ): Promise<ServiceLicense>;
  list(projectId: string): Promise<ServiceLicense[]>;
  listTypes(): Promise<LicenseType[]>;
  listPlans(projectId: string): Promise<LicensePlan[]>;
  renew(licenseId: string, durationDays?: number, note?: string): Promise<ServiceLicense>;
  validate(
    projectId: string,
    licenseKey: string,
    deviceFingerprint: string,
  ): Promise<LicenseValidationResult>;
  create(input: CreateLicenseInput): Promise<ServiceLicense>;
  update(
    licenseId: string,
    operation: "renew" | "status" | "extend" | "plan",
    payload: Record<string, unknown>,
  ): Promise<ServiceLicense>;
  listDevices(licenseId: string): Promise<LicenseDevice[]>;
  listHistory(licenseId: string): Promise<LicenseAuditEntry[]>;
  manageDevice(deviceId: string, operation: "block" | "remove", reason?: string): Promise<void>;
  resetDevices(licenseId: string, reason: string): Promise<number>;
  listAdminPlans(projectId: string): Promise<LicensePlan[]>;
  savePlan(projectId: string, plan: LicensePlan): Promise<LicensePlan>;
  deleteInactivePlan(projectId: string, planCode: string): Promise<{ reassignedLicenses: number }>;
  assignWithPayment(input: LicenseBillingInput): Promise<ServiceLicense>;
  renewWithPayment(input: LicenseBillingInput): Promise<ServiceLicense>;
}

export interface PaymentService {
  list(projectId: string): Promise<ServicePayment[]>;
  listAdmin(projectId: string): Promise<ServicePayment[]>;
  record(input: LicenseBillingInput): Promise<ServicePayment>;
  updateStatus(
    paymentId: string,
    status: ServicePayment["status"],
    notes?: string,
  ): Promise<ServicePayment>;
  update(input: UpdatePaymentInput): Promise<ServicePayment>;
  remove(paymentId: string, reason: string): Promise<void>;
  previewCancellation(paymentId: string): Promise<PaymentCancellationPreview>;
  cancelSafe(paymentId: string, reason: string): Promise<PaymentCancellationPreview>;
  previewCharge(
    licenseId: string,
    plan: string,
    applicationRule: ChargePlanInput["applicationRule"],
  ): Promise<BillingPreview>;
  chargeAndAssign(input: ChargePlanInput): Promise<BillingReceipt>;
  receipt(paymentId: string): Promise<BillingReceipt>;
  repairReceipt(paymentId: string): Promise<BillingReceipt>;
}

export interface LicenseAuditLogService {
  list(projectId: string): Promise<HistoryEntry[]>;
}

export interface AuditEvent {
  id: number;
  actorId: string | null;
  actorEmail: string | null;
  action: string;
  entityType: string;
  entityId: string | null;
  metadata: Record<string, unknown>;
  ipAddress: string | null;
  userAgent: string | null;
  createdAt: string;
}

export type AuditArea =
  "clientes" | "comercial" | "cobros" | "licencias" | "administracion" | "otros";

export type AuditImportance = "normal" | "important" | "critical";

export interface BusinessAuditEvent extends AuditEvent {
  actorName: string;
  actorRole: string;
  actionLabel: string;
  area: AuditArea;
  importance: AuditImportance;
  entityLabel: string;
  reason: string | null;
  totalCount: number;
}

export interface AuditService {
  list(projectId: string, limit?: number): Promise<AuditEvent[]>;
  listBusiness(
    projectId: string,
    from: string,
    to: string,
    limit?: number,
  ): Promise<BusinessAuditEvent[]>;
}

export interface UsageAnalyticsFilters {
  from: string;
  to: string;
  plan?: string;
  licenseStatus?: LicenseStatus;
  source?: string;
  campaign?: string;
  appVersion?: string;
}

export interface UsageAnalyticsDay {
  date: string;
  newUsers: number;
  trials: number;
  paidLicenses: number;
  activeUsers: number;
  weeklyActiveUsers: number;
  monthlyActiveUsers: number;
  logins: number;
  renewals: number;
  expired: number;
  revenueCUP: number;
  revenueUSD: number;
  revenueEUR: number;
}

export interface UsageAnalyticsDimensions {
  sources: string[];
  campaigns: string[];
  versions: string[];
}

export interface RetentionMetrics {
  cohortCount: number;
  eligible7: number;
  eligible30: number;
  retained7: number;
  retained30: number;
  retention7Rate: number;
  retention30Rate: number;
  trialUsers: number;
  paidUsers: number;
  trialToPaidRate: number;
}

export interface UsageAnalyticsService {
  series(projectId: string, filters: UsageAnalyticsFilters): Promise<UsageAnalyticsDay[]>;
  dimensions(projectId: string): Promise<UsageAnalyticsDimensions>;
  retention(
    projectId: string,
    filters: Pick<UsageAnalyticsFilters, "plan" | "source" | "campaign">,
  ): Promise<RetentionMetrics>;
}

export type CommercialLeadStatus =
  "new" | "contacted" | "interested" | "trial" | "ready_to_charge" | "customer" | "not_interested";
export type CommercialSource =
  "whatsapp" | "facebook" | "instagram" | "sms" | "referral" | "direct" | "other";

export interface CommercialLead {
  id: string;
  name: string;
  phone: string;
  email: string | null;
  source: CommercialSource;
  medium: string | null;
  campaign: string | null;
  referralCode: string | null;
  referredByUserId: string | null;
  referredByName: string | null;
  status: CommercialLeadStatus;
  notes: string | null;
  responsibleId: string | null;
  responsibleName: string | null;
  userId: string | null;
  createdAt: string;
  lastInteractionAt: string | null;
  nextActionAt: string | null;
  registered: boolean;
  trialStarted: boolean;
  paid: boolean;
  renewalCount: number;
  revenue: Record<string, number>;
}

export interface CommercialCampaign {
  id: string;
  name: string;
  source: CommercialSource;
  medium: string | null;
  status: "draft" | "active" | "paused" | "closed";
  startsAt: string | null;
  endsAt: string | null;
}

export interface CommercialLeadHistoryEntry {
  id: string | number;
  eventType: string;
  previousValue: string | null;
  newValue: string | null;
  note: string | null;
  actorId: string;
  actorName: string | null;
  actorEmail: string | null;
  createdAt: string;
}

export interface CommercialMetrics {
  totalLeads: number;
  registered: number;
  trials: number;
  paid: number;
  notConverted: number;
  conversionRate: number;
  topSource: string;
  topCampaign: string;
}

export interface CommercialLeadInput {
  id?: string;
  name: string;
  phone: string;
  email?: string;
  source: CommercialSource;
  medium?: string;
  campaignId?: string;
  campaign?: string;
  referralCode?: string;
  referredByUserId?: string;
  status: CommercialLeadStatus;
  notes?: string;
  responsibleId?: string;
  nextActionAt?: string;
  userId?: string;
}

export interface CommercialService {
  listLeads(projectId: string): Promise<CommercialLead[]>;
  saveLead(projectId: string, input: CommercialLeadInput): Promise<string>;
  addNote(projectId: string, leadId: string, note: string): Promise<void>;
  listLeadHistory(projectId: string, leadId: string): Promise<CommercialLeadHistoryEntry[]>;
  listCampaigns(projectId: string): Promise<CommercialCampaign[]>;
  saveCampaign(
    projectId: string,
    campaign: Omit<CommercialCampaign, "id"> & { id?: string },
  ): Promise<string>;
  metrics(projectId: string): Promise<CommercialMetrics>;
}

export type PreinvoiceStatus = "prepared" | "sent" | "pending" | "paid" | "expired" | "cancelled";
export type ExchangeRateMode = "manual" | "automatic";
export type ReferralRewardStatus = "pending" | "earned" | "applied" | "reverted";

export interface P0ASettings {
  projectId: string;
  baseCurrency: Currency;
  chargeCurrency: Currency;
  rateMode: ExchangeRateMode;
  currentRate: number;
  rateSource: string;
  rateUpdatedAt: string;
  testModeEnabled: boolean;
  referralRewardDays: number;
  canManageSettings: boolean;
  canManageWhatsapp: boolean;
}

export interface MarketplaceReferralRewardSettings {
  rewardMode: "legacy_days" | "marketplace_wallet_credit";
  rewardEnabled: boolean;
  rewardAmount: number;
  rewardCurrency: Currency;
  rewardRuleVersion: number;
  rewardEffectiveAt: string;
}

export interface ExchangeRateHistoryEntry {
  id: string | number;
  baseCurrency: Currency;
  chargeCurrency: Currency;
  rate: number;
  rateMode: ExchangeRateMode;
  rateSource: string;
  changedBy: string | null;
  createdAt: string;
}

export interface DocumentIdentitySnapshot {
  project_id: string;
  name: string;
  description: string | null;
  logo_url: string | null;
  icon_url: string | null;
  primary_color: string;
  secondary_color: string;
  whatsapp: string | null;
  support_email: string | null;
  website_url: string | null;
  privacy_url: string | null;
  terms_url: string | null;
  captured_at: string;
}

export interface Preinvoice {
  id: string;
  number: number;
  clientId: string;
  planCode: string;
  basePrice: number;
  baseCurrency: Currency;
  exchangeRate: number;
  exchangeRateSource: string;
  chargeCurrency: Currency;
  chargeAmount: number;
  status: PreinvoiceStatus;
  isTest: boolean;
  identitySnapshot: DocumentIdentitySnapshot;
  planSnapshot: Record<string, unknown>;
  issuedAt: string;
  expiresAt: string;
  paidPaymentId: string | null;
  createdBy: string;
  createdAt: string;
}

export interface CreatePreinvoiceInput {
  projectId: string;
  clientId: string;
  planCode: string;
  chargeCurrency?: Currency;
  exchangeRate?: number;
  rateSource?: string;
  isTest?: boolean;
}

export interface PreinvoiceConfirmationPreview {
  preinvoiceId: string;
  clientId: string;
  planName: string;
  previousExpiresAt: string | null;
  newStartedAt: string;
  newExpiresAt: string | null;
  expectedAmount: number;
  currency: Currency;
  exchangeRate: number;
  exchangeRateSource: string;
  expiresAt: string;
  isTest: boolean;
}

export interface ConfirmPreinvoicePaymentInput {
  projectId: string;
  preinvoiceId: string;
  receivedAmount: number;
  currency: Currency;
  method: "cash" | "transfer" | "other";
  reference?: string;
  chargedAt: string;
  notes?: string;
  idempotencyKey: string;
}

export interface P0AFoundationService {
  settings(projectId: string): Promise<P0ASettings>;
  updateExchangeSettings(
    projectId: string,
    input: Pick<
      P0ASettings,
      "baseCurrency" | "chargeCurrency" | "rateMode" | "currentRate" | "rateSource"
    >,
  ): Promise<P0ASettings>;
  setTestMode(projectId: string, enabled: boolean): Promise<boolean>;
  setReferralRewardDays(projectId: string, rewardDays: number): Promise<number>;
  marketplaceReferralRewardSettings(projectId: string): Promise<MarketplaceReferralRewardSettings>;
  setMarketplaceReferralRewardSettings(
    projectId: string,
    input: Pick<
      MarketplaceReferralRewardSettings,
      "rewardEnabled" | "rewardAmount" | "rewardCurrency"
    >,
  ): Promise<MarketplaceReferralRewardSettings>;
  exchangeRateHistory(projectId: string, limit?: number): Promise<ExchangeRateHistoryEntry[]>;
  createPreinvoice(input: CreatePreinvoiceInput): Promise<string>;
  listPreinvoices(projectId: string, includeTest?: boolean): Promise<Preinvoice[]>;
  previewPreinvoiceConfirmation(
    projectId: string,
    preinvoiceId: string,
    chargedAt: string,
  ): Promise<PreinvoiceConfirmationPreview>;
  confirmPreinvoicePayment(input: ConfirmPreinvoicePaymentInput): Promise<BillingReceipt>;
  setPreinvoiceStatus(
    projectId: string,
    preinvoiceId: string,
    status: Exclude<PreinvoiceStatus, "prepared" | "expired">,
    paymentId?: string,
  ): Promise<void>;
  registerReferral(
    projectId: string,
    referrerUserId: string,
    referredUserId: string,
    referralCode?: string,
    isTest?: boolean,
  ): Promise<string>;
  createReferralReward(
    projectId: string,
    relationshipId: string,
    paymentId: string,
    isTest?: boolean,
  ): Promise<string>;
  deleteTestData(projectId: string): Promise<{
    preinvoices: number;
    payments: number;
    receipts: number;
    referralRewards: number;
    referralRelationships: number;
  }>;
}

export interface ClientReferralSummary {
  code: string;
  link: string | null;
  canLinkReferrer: boolean;
  referredBy: {
    relationshipId: string;
    userId: string;
    name: string;
    code: string | null;
    createdAt: string;
  } | null;
  referredCount: number;
  earnedRewards: number;
  appliedRewards: number;
  pendingDays: number;
  appliedDays: number;
}

export interface ReferralOverviewRow {
  relationshipId: string;
  referrerName: string;
  referredName: string;
  code: string | null;
  status: ReferralRewardStatus;
  days: number | null;
  createdAt: string;
}

export interface ReferralOverview {
  relationships: number;
  converted: number;
  appliedRewards: number;
  deliveredDays: number;
  rows: ReferralOverviewRow[];
}

export type ReferralQualificationMode = "registration" | "first_payment";
export type ReferralCampaignStatus = "active" | "closed";

export interface ReferralCampaign {
  id: string;
  name: string;
  status: ReferralCampaignStatus;
  qualificationMode: ReferralQualificationMode;
  rewardDays: number;
  startsAt: string;
  endsAt: string | null;
  createdAt: string;
}

export interface StartReferralCampaignInput {
  name: string;
  qualificationMode: ReferralQualificationMode;
  rewardDays: number;
}

export interface ReferralService {
  clientSummary(projectId: string, clientId: string): Promise<ClientReferralSummary>;
  linkReferrer(projectId: string, clientId: string, code: string): Promise<string>;
  overview(projectId: string): Promise<ReferralOverview>;
  listCampaigns(projectId: string): Promise<ReferralCampaign[]>;
  startCampaign(projectId: string, input: StartReferralCampaignInput): Promise<string>;
}

export type MobileAnnouncementCategory = "general" | "app_update";

export interface MobilePushAudience {
  projectId: string;
  eligibleAndroidUsers: number;
  enabledAndroidTokens: number;
}

export interface SendMobileAnnouncementInput {
  category: MobileAnnouncementCategory;
  title: string;
  body: string;
  releaseVersion?: string;
  actionUrl?: string;
}

export interface MobileAnnouncementResult {
  ok: boolean;
  broadcastId: string;
  kind: string;
  targetPlatform: "android";
  queuedUsers: number;
}

export interface MobileCommunicationService {
  audience(projectId: string): Promise<MobilePushAudience>;
  send(projectId: string, input: SendMobileAnnouncementInput): Promise<MobileAnnouncementResult>;
}

export interface Client360Device {
  id: string;
  label: string | null;
  firstSeenAt: string;
  lastSeenAt: string;
  revokedAt: string | null;
}

export interface Client360Payment {
  id: string;
  licenseId: string | null;
  preinvoiceId: string | null;
  plan: string;
  planName: string;
  amount: number;
  currency: Currency;
  method: ServicePayment["method"];
  reference: string;
  status: ServicePayment["status"];
  notes: string | null;
  chargedAt: string;
  createdAt: string;
  receiptId: string | null;
  receiptNumber: string | null;
  isTest: boolean;
}

export interface Client360Preinvoice {
  id: string;
  number: number;
  planCode: string;
  planName: string;
  chargeAmount: number;
  chargeCurrency: Currency;
  status: PreinvoiceStatus;
  isTest: boolean;
  issuedAt: string;
  expiresAt: string;
  paidPaymentId: string | null;
}

export interface Client360ReferralPerson {
  relationshipId: string;
  userId: string;
  name: string;
  email?: string;
  referralCode: string | null;
  createdAt: string;
  isTest: boolean;
  rewardStatus: ReferralRewardStatus | null;
  rewardDays: number | null;
}

export interface Client360Activity {
  id: string;
  type:
    | "registration"
    | "license"
    | "preinvoice"
    | "payment"
    | "document"
    | "commercial"
    | "referral"
    | "audit";
  title: string;
  description: string | null;
  occurredAt: string;
}

export interface Client360Adoption {
  score: number;
  level: "Alta" | "Media" | "Baja" | "Sin actividad";
  usageProfile:
    "Completo" | "Finanzas" | "Operación" | "Básico" | "Solo configuración" | "Sin actividad";
  lastActivityAt: string | null;
  daysSinceActivity: number | null;
  activeDays30: number;
  records30: number;
  activeWeeks30: number;
  entityTypes30: number;
  breakdown: {
    frequency: number;
    recency: number;
    consistency: number;
    depth: number;
  };
}

export interface Client360 {
  permissions: { licenses: boolean; payments: boolean; commercial: boolean; audit: boolean };
  client: {
    id: string;
    email: string;
    displayName: string;
    phone: string | null;
    avatarUrl: string | null;
    registeredAt: string;
  };
  license: null | {
    id: string;
    licenseKey: string;
    licenseType: string;
    planCode: string;
    planName: string;
    status: LicenseStatus;
    activatedAt: string | null;
    expiresAt: string | null;
    lastRenewedAt: string | null;
    maxDevices: number;
    activeDevices: number;
    devices: Client360Device[];
  };
  lastPayment: null | Pick<
    Client360Payment,
    "id" | "amount" | "currency" | "status" | "chargedAt" | "plan" | "planName"
  >;
  commercial: null | {
    id: string;
    source: CommercialSource;
    medium: string | null;
    campaign: string | null;
    referralCode: string | null;
    referredById: string | null;
    referredByName: string | null;
    status: CommercialLeadStatus;
    responsibleId: string | null;
    responsibleName: string | null;
    notes: string | null;
    lastInteractionAt: string | null;
    nextActionAt: string | null;
  };
  billing: null | {
    preinvoices: Client360Preinvoice[];
    payments: Client360Payment[];
    receipts: Array<{
      id: string;
      paymentId: string;
      receiptNumber: string;
      createdAt: string;
      isTest: boolean;
    }>;
  };
  referrals: null | {
    rewardDays: number;
    referredBy: Client360ReferralPerson | null;
    referredClients: Client360ReferralPerson[];
  };
  activity: Client360Activity[];
}

export interface Client360Service {
  get(projectId: string, clientId: string): Promise<Client360>;
}

export interface MarketplaceOverview {
  driversTotal: number;
  driversActive: number;
  driversSuspended: number;
  driversTrialActive: number;
  driversPostTrialActive: number;
  jobsPublished: number;
  jobsActive: number;
  jobsIncidentOpen: number;
  jobsIncidentResolved: number;
  pendingTopups: number | null;
}
export interface MarketplaceCursor {
  at: string;
  id: string;
  score?: number;
}
export interface MarketplacePage<T> {
  items: T[];
  nextCursor: MarketplaceCursor | null;
}
export interface MarketplaceDriver {
  userId: string;
  displayName: string;
  phone: string | null;
  status: string;
  activatedAt: string | null;
  suspendedAt: string | null;
  suspensionReason: string | null;
  createdAt: string;
  trialStartedAt: string | null;
  trialEndsAt: string | null;
  trialActive: boolean;
  initialDepositConfirmed: boolean;
  vehicleId: string | null;
  vehicleName: string | null;
  vehicleStatus: string | null;
  vehicleCategoryCode: string | null;
  vehiclePropulsionCode: string | null;
  vehicleBrand: string | null;
  vehicleModel: string | null;
  isActiveAssignment: boolean | null;
  isAvailable: boolean | null;
  services: string[];
  walletTotalBalance: number | null;
  walletReservedBalance: number | null;
  walletAvailableBalance: number | null;
}
export interface MarketplaceDriver360 {
  account: {
    id: string;
    displayName: string;
    phone: string | null;
    email: string | null;
    createdAt: string;
  } | null;
  driver: {
    status: string;
    createdAt: string;
    activatedAt: string | null;
    suspendedAt: string | null;
    suspensionReason: string | null;
  };
  vehicles: Array<{
    vehicle: {
      id: string;
      name: string;
      brand: string | null;
      model: string | null;
      year: number | null;
      categoryCode: string | null;
      propulsionCode: string | null;
      registration: string | null;
      marketplaceStatus: string | null;
    };
    assignment: {
      isActive: boolean;
      isAvailable: boolean;
      acceptingJobs: boolean;
    } | null;
    services: string[];
  }>;
  promotion: {
    startedAt: string;
    endsAt: string;
    durationDaysSnapshot: number;
    ruleVersionSnapshot: number;
  } | null;
  jobsSummary: {
    total: number;
    completedOrSettled: number;
    active: number;
  };
  referral: {
    code: string | null;
    referredCount: number;
    rewardedCount: number;
  };
  ratings: {
    count: number;
    average: number;
  };
  incidents: number;
}

export interface MarketplaceDriverRecordSummary {
  services: number;
  completed: number;
  active: number;
  incidents: number;
  cancelled: number;
  cancelledByDriver: number | null;
  cancelledByCustomer: number | null;
  cancelledOther: number | null;
  testServices: number;
  ratingCount: number;
  ratingAverage: number | null;
}
export interface MarketplaceDriverRecordItem {
  jobId: string;
  createdAt: string;
  status: string;
  serviceCode: string;
  finalPrice: number;
  currency: string;
  isTest: boolean;
  originText: string | null;
  destinationText: string | null;
  ratingStars: number | null;
}
export interface MarketplaceDriverRecordPage {
  summary: MarketplaceDriverRecordSummary;
  items: MarketplaceDriverRecordItem[];
  nextCursor: MarketplaceCursor | null;
}
export interface MarketplaceRefundBalanceSnapshot {
  real_before: number | string | null;
  real_after: number | string | null;
  total_after: number | string | null;
}
export interface MarketplaceRefundHistoryEntry {
  id: string;
  display_name?: string | null;
  amount: number | string;
  currency?: string;
  status: string;
  created_at: string;
  paid_at: string | null;
  reason: string;
  payment_reference: string | null;
  topup_id: string;
  ledger_transaction_id: string | null;
  balance_snapshot?: MarketplaceRefundBalanceSnapshot | null;
}
export interface MarketplaceDriverFinancial360 {
  refunds?: MarketplaceRefundHistoryEntry[];
  wallet: {
    realBalance: number;
    promotionalBalance: number;
    realReservedBalance: number;
    promotionalReservedBalance: number;
    realAvailableBalance: number;
    promotionalAvailableBalance: number;
  };
  topups: Array<{
    id: string;
    amount: number;
    currency: string;
    status: string;
    method: string;
    reference: string | null;
    requestedAt: string;
    confirmedAt: string | null;
    rejectedAt: string | null;
  }>;
  documents: Array<{
    id: string;
    documentType: string;
    documentNumber: string;
    amount: number;
    currency: string;
    concept: string;
    issuedAt: string;
  }>;
  referralCredits: Array<{
    id: string;
    amount: number;
    currency: string;
    qualifiedAt: string;
  }>;
  commissionTotal: number;
}
export interface MarketplaceJob {
  jobId: string;
  status: string;
  serviceCode: string;
  originText: string;
  destinationText: string;
  scheduledFor: string | null;
  finalPrice: number;
  currency: string;
  publishedAt: string | null;
  expiresAt: string | null;
  customerDisplayName: string | null;
  customerWhatsappPhone: string | null;
  driverUserId: string | null;
  driverDisplayName: string | null;
  driverPhone: string | null;
  vehicleId: string | null;
  vehicleName: string | null;
  billingMode: string | null;
  commissionAmountSnapshot: number | null;
  reservationStatus: string | null;
  incidentFromStatus: string | null;
  incidentOpenedAt: string | null;
  incidentReason: string | null;
  createdAt: string;
  isTest: boolean;
}
export interface MarketplaceJobDetail {
  job: Record<string, unknown>;
  serviceRequest: Record<string, unknown>;
  assignment: Record<string, unknown> | null;
  timeline: Record<string, unknown>[];
  customer: Record<string, unknown> | null;
  financial: Record<string, unknown> | null;
  incidentResolution: Record<string, unknown> | null;
}
export interface MarketplaceCustomer {
  customerId: string;
  displayName: string;
  whatsappPhone: string;
  createdAt: string;
  jobsTotal: number;
  jobsActive: number;
  jobsSettled: number;
  lastJobAt: string | null;
  distanceKm: number;
  points: number;
}

export interface MarketplaceCustomer360 {
  customer: {
    id: string;
    displayName: string;
    whatsappPhone: string;
    email: string | null;
    createdAt: string;
    updatedAt: string;
  };
  summary: {
    requestsTotal: number;
    tripsCompleted: number;
    cancellations: number;
    distanceKm: number;
    totalSpent: number;
    currency: string;
    averageTicket: number;
    lastServiceAt: string | null;
  };
  ratings: {
    givenCount: number;
    averageGiven: number;
  };
  modalities: Array<{
    serviceCode: string;
    vehicleCategoryCode: string | null;
    tripsCompleted: number;
    distanceKm: number;
    totalSpent: number;
  }>;
}

export interface MarketplaceCustomerHistoryItem {
  jobId: string;
  serviceCode: string;
  vehicleCategoryCode: string | null;
  status: string;
  originText: string;
  destinationText: string;
  scheduledFor: string | null;
  finalPrice: number;
  currency: string;
  distanceKm: number | null;
  driverUserId: string | null;
  driverDisplayName: string | null;
  ratingStars: number | null;
  ratingComment: string | null;
  createdAt: string;
  updatedAt: string;
}
export interface MarketplacePaymentMethod {
  code: string;
  name: string;
  active: boolean;
  confirmationMode: string;
  requiresReference: boolean;
  sortOrder: number;
}

export interface MarketplaceFinancialDocument {
  id: string;
  userId: string;
  topupId: string;
  documentType: string;
  documentNumber: string;
  amount: number;
  currency: string;
  concept: string;
  paymentMethod: string;
  paymentReference: string | null;
  correctionOfDocumentId: string | null;
  issuedAt: string;
}

export interface MarketplaceTopup {
  topupId: string;
  userId: string;
  driverDisplayName: string;
  driverPhone: string | null;
  amount: number;
  currency: string;
  status: string;
  method: string;
  reference: string | null;
  notes: string | null;
  wasInitialCandidate: boolean;
  initialMinimumSnapshot: number | null;
  requestedAt: string;
  confirmedAt: string | null;
  confirmedBy: string | null;
  rejectedAt: string | null;
  rejectionReason: string | null;
}
export interface MarketplaceWallet {
  userId: string;
  realBalance: number;
  promotionalBalance: number;
  realReservedBalance: number;
  promotionalReservedBalance: number;
  realAvailableBalance: number;
  promotionalAvailableBalance: number;
  driverDisplayName: string;
  driverPhone: string | null;
  currency: string;
  totalBalance: number;
  reservedBalance: number;
  availableBalance: number;
  initialDepositConfirmed: boolean;
  initialDepositConfirmedAt: string | null;
  initialDepositAmount: number | null;
  initialMinimumSnapshot: number | null;
  updatedAt: string;
}
export interface MarketplaceFinancialSettings {
  walletCurrency: string;
  initialMinimumDeposit: number;
  commissionRate: number;
  updatedAt: string;
  updatedBy: string | null;
}
export interface MarketplaceCommercialSettings {
  walletCurrency: string;
  promotionDurationDays: number;
  promotionRuleVersion: number;
  commissionRate: number;
  updatedAt: string;
  updatedBy: string | null;
}
export interface MarketplaceTestMode {
  enabled: boolean;
  targetDriverUserId: string | null;
  targetDriverDisplayName: string | null;
  forceWalletCommission: boolean;
  updatedAt: string | null;
  updatedBy: string | null;
}
export interface MarketplaceDispatchSettings {
  enabled: boolean;

  radiusSearchEnabled: boolean;

  radius1Enabled: boolean;
  radius1Km: number;

  radius2Enabled: boolean;
  radius2Km: number;

  radius3Enabled: boolean;
  radius3Km: number;

  expansionEnabled: boolean;
  expansionSeconds: number;

  ratingPriorityEnabled: boolean;

  preferredMinRatingEnabled: boolean;
  preferredMinRating: number;

  minimumRatingCountEnabled: boolean;
  minimumRatingCount: number;

  allowBelowPreferred: boolean;

  allowOutsideMaxRadius: boolean;

  applyToTestJobs: boolean;

  tieBreaker:
    | "rating_then_distance"
    | "distance_then_rating";

  updatedAt: string | null;
  updatedBy: string | null;
}

export type MarketplaceDispatchSettingsInput = Omit<
  MarketplaceDispatchSettings,
  "updatedAt" | "updatedBy"
>;

export interface MarketplaceModalityVisibility {
  serviceCode: string;
  vehicleCategoryCode: string;
  isPublished: boolean;
}
export interface MarketplacePricingTariff {
  serviceCode: string;
  serviceName: string;
  vehicleCategoryCode: string;
  basePriceUsd: number | null;
  minimumPriceUsd: number | null;
  perKmPriceUsd: number | null;
  perExtraPassengerPriceUsd: number | null;
  perStopPriceUsd: number | null;
  updatedAt: string | null;
}
export interface MarketplacePricingAdjustment {
  code: string;
  version: number;
  name: string;
  ruleKind: string;
  status: string;
  serviceCode: string;
  vehicleCategoryCodes: string[];
  adjustmentType: string;
  adjustmentValue: number;
  priority: number;
  effectiveFrom: string;
  effectiveTo: string | null;
  conditionConfig: Record<string, unknown>;
}
export interface MarketplacePricingTariffInput {
  serviceCode: string;
  vehicleCategoryCode: string;
  basePriceUsd: number;
  minimumPriceUsd: number;
  perKmPriceUsd: number;
  perExtraPassengerPriceUsd: number;
  perStopPriceUsd: number;
}
export interface MarketplaceIncident {
  jobId: string;
  serviceCode: string;
  incidentFromStatus: string | null;
  incidentReason: string;
  incidentOpenedAt: string;
  customerDisplayName: string | null;
  driverUserId: string | null;
  driverDisplayName: string | null;
  vehicleId: string | null;
  vehicleName: string | null;
  billingMode: string | null;
  commissionAmountSnapshot: number | null;
  reservationStatus: string | null;
  resolved: boolean;
  resolution: string | null;
  resolutionNote: string | null;
  resolvedAt: string | null;
  resolvedBy: string | null;
}
export interface MarketplaceIncidentResolution {
  resolutionId: string;
  resolution: string;
  resolvedAt: string;
}
export interface MarketplaceAdminService {
  overview(projectId: string): Promise<MarketplaceOverview>;
  listDrivers(
    projectId: string,
    page?: { limit?: number; cursor?: MarketplaceCursor | null },
  ): Promise<MarketplacePage<MarketplaceDriver>>;
  getDriver360(projectId: string, driverUserId: string): Promise<MarketplaceDriver360>;
  getDriverRecord(
    projectId: string,
    driverUserId: string,
    page?: { limit?: number; cursor?: MarketplaceCursor | null },
  ): Promise<MarketplaceDriverRecordPage>;
  getDriverFinancial360(
    projectId: string,
    driverUserId: string,
  ): Promise<MarketplaceDriverFinancial360>;
  listJobs(
    projectId: string,
    filters?: {
      status?: string;
      serviceCode?: string;
      limit?: number;
      cursor?: MarketplaceCursor | null;
    },
  ): Promise<MarketplacePage<MarketplaceJob>>;
  getJobDetail(projectId: string, jobId: string): Promise<MarketplaceJobDetail>;
  listCustomers(
    projectId: string,
    filters?: {
      search?: string;
      sort?: "recent" | "points_desc";
      limit?: number;
      cursor?: MarketplaceCursor | null;
    },
  ): Promise<MarketplacePage<MarketplaceCustomer>>;
  getCustomer360(projectId: string, customerId: string): Promise<MarketplaceCustomer360>;
  listCustomerHistory(
    projectId: string,
    customerId: string,
    page?: { limit?: number; cursor?: MarketplaceCursor | null },
  ): Promise<MarketplacePage<MarketplaceCustomerHistoryItem>>;
  listTopups(
    projectId: string,
    filters?: { status?: string; limit?: number; cursor?: MarketplaceCursor | null },
  ): Promise<MarketplacePage<MarketplaceTopup>>;
  listPaymentMethods(projectId: string): Promise<MarketplacePaymentMethod[]>;
  listFinancialDocuments(
    projectId: string,
    filters?: { userId?: string; limit?: number },
  ): Promise<MarketplaceFinancialDocument[]>;
  listWallets(
    projectId: string,
    page?: { limit?: number; cursor?: MarketplaceCursor | null },
  ): Promise<MarketplacePage<MarketplaceWallet>>;
  financialSettings(projectId: string): Promise<MarketplaceFinancialSettings>;
  commercialSettings(projectId: string): Promise<MarketplaceCommercialSettings>;
  dispatchSettings(projectId: string): Promise<MarketplaceDispatchSettings>;
  updateDispatchSettings(
    projectId: string,
    input: MarketplaceDispatchSettingsInput,
  ): Promise<MarketplaceDispatchSettings>;
  listIncidents(
    projectId: string,
    filters?: { resolved?: boolean; limit?: number; cursor?: MarketplaceCursor | null },
  ): Promise<MarketplacePage<MarketplaceIncident>>;
  finishJob(
    projectId: string,
    input: {
      jobId: string;
      reason: string;
      idempotencyKey: string;
    },
  ): Promise<void>;
  resolveIncident(
    projectId: string,
    input: {
      jobId: string;
      resolution: "completed" | "cancelled";
      note: string;
      idempotencyKey: string;
    },
  ): Promise<MarketplaceIncidentResolution>;
  setDriverSuspension(
    projectId: string,
    input: { userId: string; suspended: boolean; reason?: string },
  ): Promise<void>;
  createTopup(
    projectId: string,
    input: {
      userId: string;
      amount: number;
      method: string;
      reference?: string;
      notes?: string;
      idempotencyKey: string;
    },
  ): Promise<void>;
  confirmTopup(projectId: string, topupId: string, idempotencyKey: string): Promise<void>;
  confirmTopupWithReference(projectId: string, topupId: string, idempotencyKey: string, paymentReference: string): Promise<void>;
  rejectTopup(projectId: string, topupId: string, reason: string): Promise<void>;
  reverseTopup(projectId: string, topupId: string, reason: string, idempotencyKey: string): Promise<void>;
  updateFinancialSettings(
    projectId: string,
    input: { initialMinimumDeposit: number; commissionRate: number },
  ): Promise<void>;
  updateCommercialSettings(
    projectId: string,
    input: { commissionRate: number },
  ): Promise<void>;
  testMode(projectId: string): Promise<MarketplaceTestMode>;
  setTestMode(
    projectId: string,
    input: { enabled: boolean; targetDriverUserId: string | null; forceWalletCommission: boolean },
  ): Promise<MarketplaceTestMode>;
  deleteTestJob(projectId: string, input: { jobId: string; reason: string }): Promise<void>;
  deleteAllTestJobs(projectId: string, reason: string): Promise<number>;
  listModalityVisibility(projectId: string): Promise<MarketplaceModalityVisibility[]>;
  setModalityVisibility(projectId: string, input: MarketplaceModalityVisibility): Promise<void>;
  listPricingTariffs(projectId: string): Promise<MarketplacePricingTariff[]>;
  savePricingTariff(projectId: string, input: MarketplacePricingTariffInput): Promise<void>;
  listPricingAdjustments(projectId: string): Promise<MarketplacePricingAdjustment[]>;
  publishPricingAdjustment(
    projectId: string,
    input: { code: string; adjustmentValue: number; enabled: boolean },
  ): Promise<void>;
}

export interface AdminServices {
  provider: DataProvider;
  projects: ProjectService;
  projectMembers: ProjectMemberService;
  licenses: LicenseService;
  payments: PaymentService;
  licenseAuditLog: LicenseAuditLogService;
  audit: AuditService;
  usageAnalytics: UsageAnalyticsService;
  commercial: CommercialService;
  foundations: P0AFoundationService;
  client360: Client360Service;
  referrals: ReferralService;
  communications: MobileCommunicationService;
  marketplace: MarketplaceAdminService;
}
