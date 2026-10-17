"use client";
import { useEffect, useRef, useState } from "react";
import type { components } from "../../packages/api-contracts/core";
import { request, RequestError } from "../lib/browser-api";
import { xof } from "../lib/format";
import type { Session } from "../lib/admin-contracts";
import { CatalogEditor } from "./catalog-editor";
import { CatalogPreview } from './catalog-preview';
type Page = components["schemas"]["CatalogPageContract"];
type Product = components["schemas"]["CatalogProductContract"];
function BuilderGroups({ value }: { value: unknown }) {
  if (!Array.isArray(value))
    return <p>Configuration historique non lisible dans cette interface.</p>;
  if (!value.length) return <p>Aucun groupe de choix.</p>;
  return (
    <>
      {value.map((entry: unknown, index) => {
        if (!entry || typeof entry !== "object")
          return <p key={index}>Groupe historique non lisible.</p>;
        const group = entry as Record<string, unknown>;
        return (
          <section key={index}>
            <h4>
              {typeof group.title === "string"
                ? group.title
                : "Groupe sans libellé"}
            </h4>
            <p>
              Choix minimum :{" "}
              {typeof group.min === "number" ? group.min : "non renseigné"} ·
              maximum :{" "}
              {typeof group.max === "number" ? group.max : "non renseigné"}
            </p>
            <ul>
              {Array.isArray(group.options) &&
                group.options.map((entry: unknown, i) => {
                  if (!entry || typeof entry !== "object")
                    return <li key={i}>Option historique non lisible.</li>;
                  const option = entry as Record<string, unknown>;
                  return (
                    <li key={i}>
                      {typeof option.label === "string"
                        ? option.label
                        : "Option sans libellé"}{" "}
                      ·{" "}
                      {typeof option.priceDelta === "number"
                        ? xof(option.priceDelta)
                        : "Supplément non renseigné"}{" "}
                      ·{" "}
                      {option.available === true
                        ? "Disponible"
                        : "Indisponible ou non renseigné"}
                      {Array.isArray(option.allergens) && (
                        <p>
                          Allergènes :{" "}
                          {option.allergens
                            .filter((v) => typeof v === "string")
                            .join(", ") || "non renseignés"}
                        </p>
                      )}
                      {Array.isArray(option.incompatibleWith) &&
                        option.incompatibleWith.length > 0 && (
                          <p>
                            Incompatibilités (identifiants) :{" "}
                            {option.incompatibleWith
                              .filter((v) => typeof v === "string")
                              .join(", ")}
                          </p>
                        )}
                    </li>
                  );
                })}
            </ul>
          </section>
        );
      })}
    </>
  );
}

export function Catalog({
  session,
  kitchen,
  refresh,
  expired,
}: {
  session: Session;
  kitchen: string;
  refresh: string;
  expired: () => void;
}) {
  const [search, setSearch] = useState(""),
    [query, setQuery] = useState("");
  const [page, setPage] = useState(1),
    [selected, setSelected] = useState("");
  const [rows, setRows] = useState<Page | null>(null),
    [detail, setDetail] = useState<Product | null>(null);
  const [error, setError] = useState(""),
    [loading, setLoading] = useState(false),
    [retry, setRetry] = useState(0);
  const generation = useRef(0);
  const [editing, setEditing] = useState<Product | null>(null);
  useEffect(() => {
    const current = ++generation.current;
    let active = true;
    const valid = () => active && current === generation.current;
    setLoading(true);
    setError("");
    setRows(null);
    setDetail(null);
    const params = new URLSearchParams({
      page: String(page),
      limit: "25",
      search: query,
    });
    if (kitchen !== "global") params.set("kitchenId", kitchen);
    void (async () => {
      const result = await request<Page>(
        "/api/core/admin/catalog/products?" + params,
      );
      if (!valid()) return;
      setRows(result);
      // A product removed from this page/selection is never kept as a stale detail.
      if (selected && result.items.some((p) => p.id === selected)) {
        const product = await request<Product>(
          "/api/core/admin/catalog/products/" + selected,
        );
        if (valid() && (kitchen === "global" || product.kitchenId === kitchen))
          setDetail(product);
      }
    })()
      .catch((e) => {
        if (!valid()) return;
        setRows(null);
        setDetail(null);
        if (e instanceof RequestError && e.status === 403) setEditing(null);
        if (e instanceof RequestError && e.status === 401) expired();
        else
          setError(e instanceof Error ? e.message : "Catalogue indisponible.");
      })
      .finally(() => {
        if (valid()) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [kitchen, page, query, selected, refresh, retry, expired]);
  function reset() {
    generation.current++;
    setSelected("");
    setDetail(null);
  }
  if (editing)
    return (
      <CatalogEditor
        key={editing.id + ":" + editing.version}
        product={editing}
        session={session}
        expired={expired}
        close={() => {
          setEditing(null);
          setRetry((v) => v + 1);
        }}
        saved={() => {
          setEditing(null);
          setRetry((v) => v + 1);
        }}
      />
    );
  return (
    <section
      className="catalog"
      aria-label="Catalogue des produits"
      aria-busy={loading}
    >
      <p>
        Catalogue central. Les compositions sont validées et tarifées par le
        serveur.
      </p>
      <form
        className="search"
        onSubmit={(e) => {
          e.preventDefault();
          reset();
          setPage(1);
          setQuery(search.trim());
          setRetry((v) => v + 1);
        }}
      >
        <label>
          Rechercher un produit
          <input
            value={search}
            maxLength={100}
            onChange={(e) => setSearch(e.target.value)}
          />
        </label>
        <button>Rechercher</button>
      </form>
      {error && (
        <div role="alert" className="error">
          {error}{" "}
          <button onClick={() => setRetry((v) => v + 1)}>
            Réessayer le catalogue
          </button>
        </div>
      )}
      {loading && <p role="status">Lecture du catalogue…</p>}
      {rows && (
        <>
          <p>
            Page {page} · {rows.items.length} produit(s) affiché(s) /{" "}
            {rows.total}
          </p>
          {!rows.items.length ? (
            <p className="panel">
              Aucun produit dans ce périmètre ou pour cette recherche.
            </p>
          ) : (
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>Produit</th>
                    <th>Statut</th>
                    <th>Disponibilité</th>
                    <th>Prix de base</th>
                    <th>Détail</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.items.map((p) => (
                    <tr key={p.id}>
                      <td>{p.name}</td>
                      <td>{p.status}</td>
                      <td>{p.available ? "Disponible" : "Indisponible"}</td>
                      <td>{xof(p.basePriceMinor)}</td>
                      <td>
                        <button
                          className="secondary"
                          onClick={() => {
                            generation.current++;
                            setDetail(null);
                            setSelected(p.id);
                            setRetry((v) => v + 1);
                          }}
                        >
                          Consulter {p.name}
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <div className="pagination">
            <button
              disabled={loading || page <= 1}
              onClick={() => {
                reset();
                setPage((v) => v - 1);
              }}
            >
              Précédent
            </button>
            <button
              disabled={loading || !rows.hasMore}
              onClick={() => {
                reset();
                setPage((v) => v + 1);
              }}
            >
              Suivant
            </button>
          </div>
        </>
      )}
      {detail && (
        <section className="panel" aria-label="Détail du produit">
          <h2>{detail.name}</h2>
          {kitchen !== "global" &&
            detail.kitchenId === kitchen &&
            detail.status !== "ARCHIVED" &&
            session.capabilities.permissions.includes("catalog.write") &&
            !editing && (
              <button onClick={() => setEditing(structuredClone(detail))}>
                Modifier le produit
              </button>
            )}
          <p>{detail.description || "Aucune description renseignée."}</p>
          <p>
            {detail.id} · Version {detail.version} · Cuisine{" "}
            {detail.kitchenId ?? "non affectée"}
          </p>
          <p>
            Préparation : {detail.prepMinutes} min · Prix de base :{" "}
            {xof(detail.basePriceMinor)}
          </p>
          <p>
            Stock physique : {detail.stockQuantity} · Réservé :{" "}
            {detail.reservedQuantity} · Disponible :{" "}
            {detail.stockQuantity - detail.reservedQuantity}
          </p>
          <h3>Allergènes déclarés</h3>
          <p>{detail.allergens.join(", ") || "Aucun allergène renseigné."}</p>
          <p className="muted">
            Ces informations ne garantissent pas l’absence de contamination
            croisée.
          </p>
          <h3>Variantes</h3>
          {detail.variants.length ? (
            <ul>
              {detail.variants.map((v) => (
                <li key={v.id}>
                  {v.name} · {v.sku} · {xof(v.priceMinor)} ·{" "}
                  {v.available ? "Disponible" : "Indisponible"}
                </li>
              ))}
            </ul>
          ) : (
            <p>Aucune variante.</p>
          )}
          <p>
            Personnalisation : {detail.configurable ? "activée" : "désactivée"}
          </p>
          <h3>Groupes Food Builder</h3>
          <BuilderGroups value={detail.modifierGroups} />
          <CatalogPreview key={detail.id + ':' + detail.version} product={detail} session={session} expired={expired} />
        </section>
      )}
    </section>
  );
}
