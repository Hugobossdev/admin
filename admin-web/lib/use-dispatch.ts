"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import type { components } from "../../packages/api-contracts/core";
import type { Session } from "./admin-contracts";
import { request, RequestError } from "./browser-api";
type Schema = components["schemas"];
export type Job = Schema["DispatchJobContract"];
export type Driver = Schema["DriverProfileContract"];
export type Intent = Schema["DispatchMutationContract"];
type Draft = {
  key: string;
  operation: string;
  resourceId: string;
  kitchenId: string;
  payload: Record<string, unknown>;
};
const prefix = "/api/core/admin/";
export function useDispatch(
  session: Session,
  kitchen: string,
  automatic: boolean,
  refresh: string,
  expired: () => void,
) {
  const [jobs, setJobs] = useState<Job[]>([]),
    [drivers, setDrivers] = useState<Driver[]>([]),
    [offset, setOffset] = useState(0),
    [driverOffset, setDriverOffset] = useState(0),
    [hasMore, setHasMore] = useState(false),
    [moreDrivers, setMoreDrivers] = useState(false),
    [selected, setSelected] = useState(""),
    [detail, setDetail] = useState<Schema["DispatchDetailContract"] | null>(
      null,
    ),
    [offers, setOffers] = useState<Schema["DispatchOfferContract"][]>([]),
    [offerOffset, setOfferOffset] = useState(0),
    [moreOffers, setMoreOffers] = useState(false),
    [incidentOffset, setIncidentOffset] = useState(0),
    [moreIncidents, setMoreIncidents] = useState(false),
    [tracking, setTracking] = useState<
      Schema["DispatchTrackingContract"] | null
    >(null),
    [map, setMap] = useState<Schema["DispatchMapContract"] | null>(null),
    [driver, setDriver] = useState<Schema["AdminDriverContract"] | null>(null),
    [driverId, setDriverId] = useState(""),
    [historyOffset, setHistoryOffset] = useState(0),
    [moreHistory, setMoreHistory] = useState(false),
    [intents, setIntents] = useState<Intent[]>([]),
    [intentPage, setIntentPage] = useState(1),
    [moreIntents, setMoreIntents] = useState(false),
    [draft, setDraft] = useState<Draft | null>(null),
    [error, setError] = useState(""),
    [notice, setNotice] = useState(""),
    [busy, setBusy] = useState(false),
    [loading, setLoading] = useState(false),
    [pickup, setPickup] = useState<{ code: string; expiresAt?: string } | null>(
      null,
    ),
    [documentLink, setDocumentLink] = useState<{
      url: string;
      expiresAt: number;
    } | null>(null);
  const revision = useRef(0),
    flight = useRef(false),
    mutation = useRef(false),
    reviewKey = useRef({ signature: "", key: "" });
  const invalidate = useCallback(() => {
    revision.current++;
  }, []);
  const canDrivers =
    session.capabilities.role === "ADMIN" &&
    session.capabilities.permissions.includes("drivers.read");
  const fail = useCallback(
    (e: unknown) => {
      setTracking(null);
      setMap(null);
      setPickup(null);
      setDocumentLink(null);
      if (e instanceof RequestError && e.status === 401) expired();
      if (e instanceof RequestError && [401, 403].includes(e.status)) {
        setJobs([]);
        setDrivers([]);
        setDetail(null);
        setDriver(null);
        setOffers([]);
        setIntents([]);
      }
      setError(e instanceof Error ? e.message : "Service indisponible.");
    },
    [expired],
  );
  const [readVersion, setReadVersion] = useState(0);
  const contextRevision = useRef(0);
  const load = useCallback(
    async (expected?: number) => {
      const rev = expected ?? revision.current;
      if (rev !== revision.current) return;
      while (flight.current) {
        await new Promise((r) => setTimeout(r, 20));
        if (rev !== revision.current) return;
      }
      flight.current = true;
      setLoading(true);
      try {
        const scope =
          kitchen === "global"
            ? ""
            : "&kitchenId=" + encodeURIComponent(kitchen);
        const [
          rows,
          profiles,
          pending,
          details,
          offerRows,
          driverDetail,
          latestTracking,
        ] = await Promise.all([
          request<Job[]>(
            prefix + "dispatch/jobs?limit=26&offset=" + offset + scope,
          ),
          canDrivers
            ? request<Driver[]>(
                prefix + "drivers?limit=26&offset=" + driverOffset,
              )
            : Promise.resolve([]),
          session.capabilities.permissions.includes("dispatch.write")
            ? request<Schema["DispatchMutationPageContract"]>(
                prefix +
                  "mutation-intents?operationGroup=dispatch&limit=25&page=" +
                  intentPage +
                  scope,
              )
            : Promise.resolve(null),
          selected
            ? request<Schema["DispatchDetailContract"]>(
                prefix +
                  "dispatch/jobs/" +
                  selected +
                  "?limit=26&offset=" +
                  incidentOffset,
              )
            : Promise.resolve(null),
          selected
            ? request<Schema["DispatchOfferContract"][]>(
                prefix +
                  "dispatch/jobs/" +
                  selected +
                  "/offers?limit=26&offset=" +
                  offerOffset,
              )
            : Promise.resolve([]),
          driverId && canDrivers
            ? request<Schema["AdminDriverContract"]>(
                prefix +
                  "drivers/" +
                  driverId +
                  "?limit=26&offset=" +
                  historyOffset +
                  scope,
              )
            : Promise.resolve(null),
          selected
            ? request<Schema["DispatchTrackingContract"]>(
                prefix + "dispatch/jobs/" + selected + "/tracking",
              )
            : Promise.resolve(null),
        ]);
        if (rev !== revision.current) return;
        setJobs(rows.slice(0, 25));
        setHasMore(rows.length > 25);
        setDrivers(profiles.slice(0, 25));
        setMoreDrivers(profiles.length > 25);
        setDetail(
          details
            ? { ...details, incidents: details.incidents.slice(0, 25) }
            : null,
        );
        setMoreIncidents((details?.incidents.length ?? 0) > 25);
        setTracking(latestTracking);
        setMap(null);
        setOffers(offerRows.slice(0, 25));
        setMoreOffers(offerRows.length > 25);
        setDriver(
          driverDetail
            ? { ...driverDetail, history: driverDetail.history.slice(0, 25) }
            : null,
        );
        setMoreHistory((driverDetail?.history.length ?? 0) > 25);
        setIntents(
          pending?.items.filter((i) => i.operation.startsWith("dispatch.")) ??
            [],
        );
        setMoreIntents(pending?.hasMore ?? false);
        setError("");
      } catch (e) {
        if (rev === revision.current) fail(e);
      } finally {
        flight.current = false;
        if (rev === revision.current) setLoading(false);
      }
    },
    [
      kitchen,
      offset,
      driverOffset,
      selected,
      offerOffset,
      incidentOffset,
      driverId,
      historyOffset,
      intentPage,
      canDrivers,
      session,
      fail,
    ],
  );
  useEffect(() => {
    revision.current++;
    let stopped = false,
      timer: ReturnType<typeof setTimeout> | undefined;
    const tick = async () => {
      if (stopped) return;
      if (document.visibilityState === "visible") await load();
      if (!stopped && automatic) timer = setTimeout(() => void tick(), 60000);
    };
    const visible = () => {
      revision.current++;
      setMap(null);
      setTracking(null);
      setPickup(null);
      setDocumentLink(null);
      clearTimeout(timer);
      if (document.visibilityState === "visible") void tick();
    };
    void tick();
    document.addEventListener("visibilitychange", visible);
    return () => {
      stopped = true;
      invalidate();
      clearTimeout(timer);
      document.removeEventListener("visibilitychange", visible);
    };
  }, [load, automatic, refresh, invalidate, readVersion]);
  useEffect(() => {
    const end = tracking?.point?.expiresAt ?? map?.expiresAt;
    if (!end) return;
    const timer = setTimeout(
      () => {
        setTracking({ state: "STALE", point: null });
        setMap(null);
      },
      Math.max(0, Date.parse(end) - Date.now()),
    );
    return () => clearTimeout(timer);
  }, [tracking, map]);
  useEffect(() => {
    if (!documentLink) return;
    const timer = setTimeout(
      () => setDocumentLink(null),
      Math.max(0, documentLink.expiresAt - Date.now()),
    );
    return () => clearTimeout(timer);
  }, [documentLink]);
  async function action(fn: (revision: number) => Promise<void>) {
    if (mutation.current) return;
    mutation.current = true;
    setBusy(true);
    setError("");
    setNotice("");
    const rev = contextRevision.current;
    try {
      await fn(rev);
    } catch (e) {
      if (rev === contextRevision.current) fail(e);
    } finally {
      mutation.current = false;
      setBusy(false);
    }
  }
  const post = <T>(path: string, body: unknown, key?: string) =>
    request<T>(prefix + path, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-csrf-token": session.csrf,
        ...(key ? { "Idempotency-Key": key } : {}),
      },
      body: JSON.stringify(body),
    });
  async function prepare(data: Draft) {
    const rev = contextRevision.current;
    setDraft(data);
    await post("mutation-intents", data);
    setDraft(null);
    setReadVersion((v) => v + 1);
    if (rev !== contextRevision.current) return;
    setNotice(
      "Action préparée et enregistrée. Vérifiez le contenu avant exécution.",
    );
  }
  function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!detail || kitchen === "global" || draft) return;
    const form = new FormData(event.currentTarget),
      operation = String(form.get("operation"));
    const payload =
      operation === "dispatch.offer"
        ? {
            driverId: String(form.get("driverId")),
            expiresInSeconds: Number(form.get("expiresInSeconds")),
          }
        : {
            driverId: String(form.get("driverId")),
            reason: String(form.get("reason")),
          };
    const data = {
      key: crypto.randomUUID(),
      operation,
      resourceId: detail.delivery.id,
      kitchenId: detail.delivery.kitchenId,
      payload,
    };
    void action(() => prepare(data));
  }
  function choose(id: string) {
    contextRevision.current++;
    revision.current++;
    setSelected(id);
    setDetail(null);
    setOffers([]);
    setTracking(null);
    setMap(null);
    setPickup(null);
    setOfferOffset(0);
    setIncidentOffset(0);
    setBusy(false);
  }
  async function locate(showMap: boolean) {
    if (!selected) return;
    const rev = revision.current;
    setMap(null);
    setTracking(null);
    await action(async () => {
      const value = await request<Schema["DispatchTrackingContract"]>(
        prefix + "dispatch/jobs/" + selected + "/tracking",
      );
      if (rev !== revision.current) return;
      setTracking(value);
      if (showMap && value.point) {
        const image = await request<Schema["DispatchMapContract"]>(
          prefix + "dispatch/jobs/" + selected + "/map",
        );
        if (
          rev === revision.current &&
          Date.parse(image.expiresAt) > Date.now()
        )
          setMap(image);
      }
    });
  }
  return {
    jobs,
    drivers,
    offset,
    setOffset,
    driverOffset,
    setDriverOffset,
    hasMore,
    moreDrivers,
    selected,
    choose,
    detail,
    offers,
    offerOffset,
    setOfferOffset,
    moreOffers,
    incidentOffset,
    setIncidentOffset,
    moreIncidents,
    driver,
    driverId,
    historyOffset,
    setHistoryOffset,
    moreHistory,
    chooseDriver: (id: string) => {
      contextRevision.current++;
      revision.current++;
      setDriver(null);
      setDocumentLink(null);
      setDriverId(id);
      setHistoryOffset(0);
    },
    tracking,
    map,
    locate,
    intents,
    intentPage,
    setIntentPage,
    moreIntents,
    draft,
    retryPrepare: () => draft && action(() => prepare(draft)),
    error,
    notice,
    busy,
    loading,
    pickup,
    documentLink,
    submit,
    load,
    intentAction: (i: Intent, verb: string) =>
      action(async () => {
        await post("mutation-intents/" + i.key + "/" + verb, {
          kitchenId: i.kitchenId,
        });
        setReadVersion((v) => v + 1);
      }),
    expire: () =>
      action(async () => {
        if (selected) {
          await post("dispatch/jobs/" + selected + "/expire-offers", {});
          setReadVersion((v) => v + 1);
        }
      }),
    pickupCode: () =>
      action(async () => {
        if (detail) {
          const rev = revision.current;
          const value = await post<{ code: string; expiresAt?: string }>(
            "dispatch/orders/" + detail.delivery.orderId + "/pickup-code",
            {},
          );
          if (rev === revision.current) setPickup(value);
        }
      }),
    review: (event: React.FormEvent<HTMLFormElement>, approve: boolean) => {
      event.preventDefault();
      const body = {
        reason: String(new FormData(event.currentTarget).get("reason")),
      };
      const path = "drivers/" + driverId + (approve ? "/approve" : "/reject"),
        signature = JSON.stringify({ path, body });
      if (reviewKey.current.signature !== signature)
        reviewKey.current = { signature, key: crypto.randomUUID() };
      void action(async (rev) => {
        await post(path, body, reviewKey.current.key);
        setReadVersion((v) => v + 1);
        if (rev !== contextRevision.current) return;
        setNotice("Décision enregistrée.");
      });
    },
    document: (fileId: string) =>
      action(async () => {
        const rev = revision.current;
        const value = await request<Schema["DriverDownloadContract"]>(
          prefix +
            "drivers/" +
            driverId +
            "/documents/" +
            fileId +
            "/download-url",
        );
        if (rev === revision.current) {
          const url = new URL(value.url);
          if (!["http:", "https:"].includes(url.protocol))
            throw Error("Lien de document invalide.");
          setDocumentLink({
            url: value.url,
            expiresAt: Date.now() + value.expiresIn * 1000,
          });
        }
      }),
  };
}
