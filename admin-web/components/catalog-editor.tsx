"use client";
import { useEffect, useRef, useState } from "react";
import type { components } from "../../packages/api-contracts/core";
import type { Session } from "../lib/admin-contracts";
import { request, RequestError } from "../lib/browser-api";
import {
  commaList,
  editableGroups,
  type CatalogEdit,
  type Group,
  type Option,
} from "../lib/catalog-editor";
type Product = components["schemas"]["CatalogProductContract"];
const option = (): Option => ({
  id: "option_" + crypto.randomUUID(),
  label: "",
  priceDelta: 0,
  available: true,
  allergens: [],
  incompatibleWith: [],
});
export function CatalogEditor({
  product,
  session,
  close,
  saved,
  expired,
}: {
  product: Product;
  session: Session;
  close: () => void;
  saved: () => void;
  expired: () => void;
}) {
  const compatible = editableGroups(product.modifierGroups);
  const [draft, setDraft] = useState<CatalogEdit>(() => ({
    expectedVersion: product.version,
    reason: "",
    name: product.name,
    basePriceMinor: product.basePriceMinor,
    available: product.available,
    prepMinutes: product.prepMinutes,
    configurable: product.configurable,
    allergens: product.allergens,
    modifierGroups: editableGroups(product.modifierGroups)
      ? structuredClone(product.modifierGroups)
      : [],
  }));
  const [pending, setPending] = useState<{
    body: CatalogEdit;
    key: string;
  } | null>(null);
  const [busy, setBusy] = useState(false),
    [error, setError] = useState(""),
    [conflict, setConflict] = useState(false);
  const mounted = useRef(true),
    flight = useRef(false);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);
  function groupChange(index: number, patch: Partial<Group>) {
    setDraft((d) => ({
      ...d,
      modifierGroups: d.modifierGroups.map((g, i) =>
        i === index ? { ...g, ...patch } : g,
      ),
    }));
  }
  function optionChange(gi: number, oi: number, patch: Partial<Option>) {
    groupChange(gi, {
      options: draft.modifierGroups[gi].options.map((o, i) =>
        i === oi ? { ...o, ...patch } : o,
      ),
    });
  }
  async function send() {
    if (flight.current || conflict || !compatible) return;
    const action = pending ?? {
      body: structuredClone(draft),
      key: crypto.randomUUID(),
    };
    flight.current = true;
    setPending(action);
    setBusy(true);
    setError("");
    try {
      await request<Product>(
        "/api/core/admin/catalog/products/" + product.id + "/configuration",
        {
          method: "PATCH",
          headers: {
            "content-type": "application/json",
            "x-csrf-token": session.csrf,
            "idempotency-key": action.key,
          },
          body: JSON.stringify(action.body),
        },
      );
      if (mounted.current) saved();
    } catch (e) {
      if (!mounted.current) return;
      if (e instanceof RequestError && e.status === 401) expired();
      else {
        setError(
          e instanceof Error
            ? e.message
            : "Résultat inconnu. Reprenez la même action.",
        );
        if (
          e instanceof RequestError &&
          [400, 403, 404, 409, 422].includes(e.status)
        ) {
          setPending(null);
          if ([403, 404, 409].includes(e.status)) setConflict(true);
        }
      }
    } finally {
      flight.current = false;
      if (mounted.current) setBusy(false);
    }
  }
  const choices = draft.modifierGroups.flatMap((g) =>
    g.options.map((o) => ({ ...o, group: g.title })),
  );
  return (
    <section className="panel catalog-editor" aria-label="Édition du produit">
      <h2>Modifier {product.name}</h2>
      <p>
        Version consultée : {product.version}. Le serveur valide les choix et
        les montants en FCFA.
      </p>
      {!compatible && (
        <p role="alert">
          Configuration historique non prise en charge : édition bloquée pour
          préserver ses règles.
        </p>
      )}
      {error && (
        <p role="alert" className="error">
          {error}
        </p>
      )}
      {pending && !busy && (
        <p>
          Résultat incertain. Le contenu est conservé pour reprendre la même
          action. Après fermeture, relisez le produit avant toute autre édition.
        </p>
      )}
      <form
        onSubmit={(e) => {
          e.preventDefault();
          void send();
        }}
      >
        <fieldset disabled={busy || !!pending || conflict || !compatible}>
          <legend>Informations et prix</legend>
          <label>
            Nom du produit
            <input
              required
              maxLength={160}
              value={draft.name}
              onChange={(e) => setDraft({ ...draft, name: e.target.value })}
            />
          </label>
          <label>
            Prix de base en FCFA
            <input
              type="number"
              required
              min={0}
              max={100000000}
              step={1}
              value={draft.basePriceMinor}
              onChange={(e) =>
                setDraft({ ...draft, basePriceMinor: e.target.valueAsNumber })
              }
            />
          </label>
          <label>
            Préparation en minutes
            <input
              type="number"
              required
              min={1}
              max={1440}
              step={1}
              value={draft.prepMinutes}
              onChange={(e) =>
                setDraft({ ...draft, prepMinutes: e.target.valueAsNumber })
              }
            />
          </label>
          <label>
            <input
              type="checkbox"
              checked={draft.available}
              onChange={(e) =>
                setDraft({ ...draft, available: e.target.checked })
              }
            />
            Produit disponible
          </label>
          <label>
            <input
              type="checkbox"
              checked={draft.configurable}
              onChange={(e) =>
                setDraft({ ...draft, configurable: e.target.checked })
              }
            />
            Personnalisation activée
          </label>
          <label>
            Allergènes du produit (séparés par virgules)
            <input
              defaultValue={draft.allergens.join(", ")}
              onChange={(e) =>
                setDraft((d) => ({
                  ...d,
                  allergens: commaList(e.target.value),
                }))
              }
            />
          </label>
          <h3>Groupes Food Builder</h3>
          {draft.modifierGroups.map((g, gi) => (
            <fieldset key={g.id}>
              <legend>Groupe {gi + 1}</legend>
              <label>
                Nom du groupe
                <input
                  required
                  maxLength={120}
                  value={g.title}
                  onChange={(e) => groupChange(gi, { title: e.target.value })}
                />
              </label>
              <label>
                Type de choix
                <select
                  value={g.selection}
                  onChange={(e) =>
                    groupChange(gi, {
                      selection: e.target.value as Group["selection"],
                    })
                  }
                >
                  <option value="single">Unique</option>
                  <option value="multiple">Multiple</option>
                </select>
              </label>
              <label>
                Minimum de choix
                <input
                  type="number"
                  required
                  min={0}
                  max={50}
                  step={1}
                  value={g.min}
                  onChange={(e) =>
                    groupChange(gi, { min: e.target.valueAsNumber })
                  }
                />
              </label>
              <label>
                Maximum de choix
                <input
                  type="number"
                  required
                  min={1}
                  max={50}
                  step={1}
                  value={g.max}
                  onChange={(e) =>
                    groupChange(gi, { max: e.target.valueAsNumber })
                  }
                />
              </label>
              {g.options.map((o, oi) => (
                <fieldset key={o.id}>
                  <legend>Option {oi + 1}</legend>
                  <label>
                    Libellé de l’option
                    <input
                      required
                      maxLength={120}
                      value={o.label}
                      onChange={(e) =>
                        optionChange(gi, oi, { label: e.target.value })
                      }
                    />
                  </label>
                  <label>
                    Supplément en FCFA
                    <input
                      type="number"
                      required
                      min={0}
                      max={100000000}
                      step={1}
                      value={o.priceDelta}
                      onChange={(e) =>
                        optionChange(gi, oi, {
                          priceDelta: e.target.valueAsNumber,
                        })
                      }
                    />
                  </label>
                  <label>
                    <input
                      type="checkbox"
                      checked={o.available}
                      onChange={(e) =>
                        optionChange(gi, oi, { available: e.target.checked })
                      }
                    />
                    Option disponible
                  </label>
                  <label>
                    Allergènes de l’option
                    <input
                      defaultValue={o.allergens.join(", ")}
                      onChange={(e) =>
                        optionChange(gi, oi, {
                          allergens: commaList(e.target.value),
                        })
                      }
                    />
                  </label>
                  <label>
                    Choix incompatibles
                    <select
                      multiple
                      value={o.incompatibleWith}
                      onChange={(e) =>
                        optionChange(gi, oi, {
                          incompatibleWith: Array.from(
                            e.target.selectedOptions,
                            (v) => v.value,
                          ),
                        })
                      }
                    >
                      {choices
                        .filter((c) => c.id !== o.id)
                        .map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.group} · {c.label || "Nouvelle option"}
                          </option>
                        ))}
                    </select>
                  </label>
                  <button
                    type="button"
                    className="secondary"
                    onClick={() =>
                      groupChange(gi, {
                        options: g.options.filter((_, i) => i !== oi),
                      })
                    }
                  >
                    Retirer cette option
                  </button>
                </fieldset>
              ))}
              <button
                type="button"
                disabled={g.options.length >= 50}
                onClick={() =>
                  groupChange(gi, { options: [...g.options, option()] })
                }
              >
                Ajouter une option
              </button>
              <button
                type="button"
                className="secondary"
                onClick={() =>
                  setDraft((d) => ({
                    ...d,
                    modifierGroups: d.modifierGroups.filter((_, i) => i !== gi),
                  }))
                }
              >
                Retirer ce groupe
              </button>
            </fieldset>
          ))}
          <button
            type="button"
            disabled={draft.modifierGroups.length >= 20}
            onClick={() =>
              setDraft((d) => ({
                ...d,
                modifierGroups: [
                  ...d.modifierGroups,
                  {
                    id: "group_" + crypto.randomUUID(),
                    title: "",
                    selection: "single",
                    min: 0,
                    max: 1,
                    options: [option()],
                  },
                ],
              }))
            }
          >
            Ajouter un groupe
          </button>
          <label>
            Motif de modification
            <input
              required
              minLength={3}
              maxLength={500}
              value={draft.reason}
              onChange={(e) => setDraft({ ...draft, reason: e.target.value })}
            />
          </label>
          <button type="submit">Enregistrer les modifications</button>
        </fieldset>
      </form>
      {pending && (
        <button disabled={busy} onClick={() => void send()}>
          Reprendre la même modification
        </button>
      )}
      <button className="secondary" disabled={busy} onClick={close}>
        {conflict ? "Fermer et relire la version actuelle" : "Fermer l’édition"}
      </button>
    </section>
  );
}
