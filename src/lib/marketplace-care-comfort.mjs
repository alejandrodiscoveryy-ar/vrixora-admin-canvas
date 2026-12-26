// Confort is an independent commercial tier. Do not infer readiness or price
// from ordinary Auto, driver identity, cached drafts, or a coercible value.
export function isPublishedCareComfort(settings, modalities) {
  return settings !== null && typeof settings === "object"
    && settings.enabled === true && settings.ready === true
    && settings.runtime_certified === true && settings.tariff_active === true
    && Number.isInteger(settings.eligible_count) && settings.eligible_count > 0
    && Array.isArray(modalities)
    && modalities.some(row => row?.service_code === "passenger" && row?.vehicle_category_code === "comfort");
}

export function isExactComfortPrice(quote) {
  return quote !== null && typeof quote === "object"
    && quote.currency === "CUP"
    && quote.pricing_vehicle_category_code === "comfort"
    && quote.pricing_breakdown?.vehicle_category_code === "comfort"
    && typeof quote.recommended_price === "number"
    && Number.isFinite(quote.recommended_price)
    && quote.recommended_price > 0;
}

export function isExactComfortProof(proof, passengerCount) {
  return proof !== null && typeof proof === "object"
    && proof.vehicle_category_code === "comfort"
    && proof.currency === "CUP"
    && proof.care_immediate_v2 === true
    && Number.isInteger(passengerCount) && passengerCount > 0
    && proof.passenger_count === passengerCount;
}
