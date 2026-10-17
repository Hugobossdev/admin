// Synthetic Core data for Playwright only. Never used by the application.
export const jobId = "30000000-0000-4000-8000-000000000001";
export const driverId = "40000000-0000-4000-8000-000000000001";
const kitchenId = "10000000-0000-4000-8000-000000000001";
let job, profiles, intents, offers, effects;
export function resetDispatch() {
  job = {
    id: jobId,
    orderId: kitchenId,
    kitchenId,
    driverId: null,
    status: "UNASSIGNED",
    fee: 750,
    pickedUpAt: null,
    deliveredAt: null,
    createdAt: new Date().toISOString(),
    updatedAt: new Date().toISOString(),
    offers: [],
  };
  profiles = [
    {
      userId: driverId,
      fullName: "Livreur recette",
      city: "Ville de recette",
      vehicleType: "MOTORCYCLE",
      vehiclePlate: "RECETTE",
      status: "APPROVED",
      availability: "AVAILABLE",
      consentTracking: false,
      documents: [],
      rejectionReason: null,
    },
    {
      userId: "40000000-0000-4000-8000-000000000002",
      fullName: "Candidat recette",
      city: "Ville de recette",
      vehicleType: "BICYCLE",
      vehiclePlate: "",
      status: "SUBMITTED",
      availability: "OFFLINE",
      consentTracking: false,
      documents: [],
      rejectionReason: null,
    },
  ];
  intents = new Map();
  offers = [];
  effects = 0;
}
resetDispatch();
export function dispatchFixture(url, method, input) {
  const path = url.pathname.replace("/api/v1/", "");
  if (path === "/__fixture/dispatch")
    return { data: { effects, job, intents: [...intents.values()] } };
  if (path === "admin/dispatch/jobs")
    return { data: Number(url.searchParams.get("offset") ?? 0) ? [] : [job] };
  if (path === "admin/drivers") return { data: profiles };
  if (path === "admin/mutation-intents") {
    if (method === "POST") {
      const old = intents.get(input.key);
      if (old && JSON.stringify(old.payload) !== JSON.stringify(input.payload))
        return { status: 409, data: {} };
      if (!old) intents.set(input.key, { ...input, state: "PREPARED" });
      return { data: intents.get(input.key) };
    }
    return {
      data: {
        items: [...intents.values()],
        hasMore: false,
        total: intents.size,
      },
    };
  }
  if (path.startsWith("admin/mutation-intents/")) {
    const [, , key, action] = path.split("/"),
      i = intents.get(key);
    if (!i) return { status: 404, data: {} };
    if (action === "execute" && i.state !== "CONFIRMED") {
      effects++;
      if (i.operation === "dispatch.offer") {
        const offer = {
          id: key,
          deliveryId: jobId,
          driverId: i.payload.driverId,
          status: "PENDING",
          createdAt: new Date().toISOString(),
          expiresAt: new Date(Date.now() + 60000).toISOString(),
        };
        offers.push(offer);
        job.offers = offers;
        job.status = "OFFERED";
      } else {
        job.driverId = i.payload.driverId;
        job.status = "ASSIGNED";
      }
      i.state = "CONFIRMED";
    }
    if (action === "abandon") i.state = "FAILED";
    if (action === "acknowledge") intents.delete(key);
    return { data: i };
  }
  if (path === "admin/dispatch/jobs/" + jobId)
    return {
      data: {
        delivery: job,
        order: {
          status: "CONFIRMED",
          paymentStatus: "SUCCEEDED",
          productionStatus: "READY",
        },
        incidents: [
          {
            id: jobId,
            driverId,
            type: "BREAKDOWN",
            description: "Incident synthétique de recette",
            status: "OPEN",
            createdAt: new Date().toISOString(),
          },
        ],
      },
    };
  if (path === "admin/dispatch/jobs/" + jobId + "/offers")
    return { data: offers };
  if (path === "admin/dispatch/jobs/" + jobId + "/tracking")
    return { data: { state: "NOT_AUTHORIZED", point: null } };
  if (path === "admin/dispatch/jobs/" + jobId + "/map")
    return { status: 409, data: {} };
  if (path.endsWith("/expire-offers")) return { data: { expired: 0 } };
  if (path.endsWith("/pickup-code"))
    return {
      data: {
        code: "987654",
        expiresAt: new Date(Date.now() + 60000).toISOString(),
      },
    };
  const profile = profiles.find((p) =>
    path.startsWith("admin/drivers/" + p.userId),
  );
  if (profile) {
    if (method === "POST") {
      if (profile.status !== "SUBMITTED") return { status: 409, data: {} };
      profile.status = path.endsWith("/approve") ? "APPROVED" : "REJECTED";
      profile.rejectionReason = path.endsWith("/reject") ? input.reason : null;
    }
    return {
      data: { profile, history: job.driverId === profile.userId ? [job] : [] },
    };
  }
  return null;
}
