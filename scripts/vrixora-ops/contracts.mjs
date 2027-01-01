export const PROJECT_ID = 'dfb41cea-a812-46f2-b511-7a60bd3d78af';
export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const DELEGATED_RPC = Object.freeze({
  admin_tuktuk_company_profile_v2:'company-profile',tuktuk_company_contract_history:'company-contract-history',tuktuk_company_manual_days_v1:'company-journals',
  admin_tuktuk_company_profile_rename_v2:'company-rename',admin_tuktuk_company_profile_contact_v2:'company-contact',admin_tuktuk_company_contract_terms_v2:'company-contract-terms',admin_tuktuk_company_manual_terms_v2:'company-manual-terms',tuktuk_company_manual_adjust_assignment_v1:'company-adjust-journal',tuktuk_company_manual_record_v1:'company-record-journal',admin_get_marketplace_driver_360:'driver-summary',admin_get_marketplace_driver_financial_360:'driver-wallet',
});
export const DELEGATED_READ_RPC=Object.freeze({
 admin_get_marketplace_job_detail:'care-job-detail',
 admin_marketplace_dispatch_references_ready:'ride-reference-ready',
 admin_lookup_marketplace_dispatch_reference:'ride-reference',
 admin_get_marketplace_overview:'ride-overview',
 admin_get_marketplace_job_radar_analysis:'ride-radar',
});
export const DELEGATED_TRANSPORT_RPC=Object.freeze({
 admin_lookup_marketplace_care_customer:'customer-lookup',admin_register_marketplace_care_customer:'customer-register',
 admin_marketplace_care_attested_confirmation_ready:'care-ready',admin_marketplace_care_manual_price_ready:'care-manual-ready',admin_list_marketplace_whatsapp_quotes:'care-list',
 admin_prepare_marketplace_whatsapp_quote:'care-prepare',admin_prepare_marketplace_care_manual_quote:'care-prepare-manual',admin_prepare_marketplace_care_corrected_quote:'care-correct',
 admin_mark_marketplace_whatsapp_quote_sent:'care-mark-sent',admin_confirm_marketplace_care_quote_attested:'care-confirm',admin_publish_marketplace_whatsapp_accepted_job:'care-publish',
 admin_publish_marketplace_care_manual_job:'care-publish-manual',
 admin_marketplace_scheduled_assignments_ready:'reservation-ready',admin_list_marketplace_scheduled_assignments:'reservation-list',
 admin_list_marketplace_scheduled_drivers:'reservation-drivers',admin_create_marketplace_scheduled_assignment:'reservation-create',admin_record_marketplace_scheduled_customer_confirmation:'reservation-confirm',
});
export class OpsError extends Error {
  constructor(code, { uncertain = false, requestKey = undefined } = {}) {
    super(code);
    this.name = 'OpsError'; this.code = code; this.uncertain = uncertain;
    if (requestKey) this.requestKey = requestKey;
  }
}

export const DELEGATED_DIRECT_RPC=Object.freeze({
 admin_marketplace_direct_assignment_ready_v1:'direct-ready',
 admin_list_marketplace_direct_assignment_drivers_v1:'direct-drivers',
 admin_assign_marketplace_job_attested_v1:'direct-assign',
});
