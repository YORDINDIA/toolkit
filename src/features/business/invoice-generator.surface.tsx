import { useEffect, useMemo, useState } from "react";
import { Download, FilePlus2, Plus, Printer, Trash2 } from "lucide-react";
import type { FeatureSurface, FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";
import type { LineItem } from "./helpers/pdf";

const CURRENCIES = [
  "USD", "EUR", "GBP", "INR", "CAD", "AUD", "JPY", "CHF",
  "SGD", "AED", "SEK", "NOK", "DKK", "PLN", "MXN", "NZD",
];

const DOC_TITLES: Record<string, { title: string; prefix: string; showPrices: boolean }> = {
  "invoice-generator": { title: "tool.invoice.docType.invoice", prefix: "INV", showPrices: true },
  "receipt-generator": { title: "tool.invoice.docType.receipt", prefix: "RCPT", showPrices: true },
  "quote-generator": { title: "tool.invoice.docType.quote", prefix: "QUO", showPrices: true },
  "bill-generator": { title: "tool.invoice.docType.bill", prefix: "BILL", showPrices: true },
  "expense-report": { title: "tool.invoice.docType.expenseReport", prefix: "EXP", showPrices: true },
  "packing-slip": { title: "tool.invoice.docType.packingSlip", prefix: "PACK", showPrices: false },
  "invoice-hours": { title: "tool.invoice.docType.timesheetInvoice", prefix: "TIME", showPrices: true },
  "purchase-order": { title: "tool.invoice.docType.purchaseOrder", prefix: "PO", showPrices: true },
  "proforma-invoice": { title: "tool.invoice.docType.proformaInvoice", prefix: "PRO", showPrices: true },
  "credit-note": { title: "tool.invoice.docType.creditNote", prefix: "CR", showPrices: true },
};

interface InvoiceDraft {
  number: string;
  date: string;
  dueDate: string;
  currency: string;
  from: string;
  to: string;
  items: LineItem[];
  taxRate: number;
  discount: number;
  notes: string;
}

function makeDefaultDraft(specId: string): InvoiceDraft {
  const meta = DOC_TITLES[specId] ?? DOC_TITLES["invoice-generator"];
  const today = new Date().toISOString().slice(0, 10);
  const due = new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);
  const defaultItems: LineItem[] = specId === "invoice-hours"
    ? [{ description: "Product design & engineering", quantity: 12, rate: 95, taxPercent: 0 }]
    : specId === "packing-slip"
      ? [{ description: "Studio monitor stand", quantity: 2, rate: 0, taxPercent: 0 }, { description: "USB-C braided cable (2m)", quantity: 4, rate: 0, taxPercent: 0 }]
      : [{ description: "Consulting services", quantity: 1, rate: 500, taxPercent: 0 }];
  return {
    number: `${meta.prefix}-001`,
    date: today,
    dueDate: specId === "receipt-generator" || specId === "packing-slip" ? "" : due,
    currency: "USD",
    from: "Your Studio LLC\n123 Market Street\nSan Francisco, CA",
    to: "Acme Client Inc.\n450 Mission Street\nSan Francisco, CA",
    items: defaultItems,
    taxRate: 0,
    discount: 0,
    notes: "Thank you for your business.",
  };
}

function draftStorageAvailable(): boolean {
  try { return !!window.localStorage; } catch { return false; }
}

function loadSavedDraft(specId: string): InvoiceDraft {
  if (!draftStorageAvailable()) return makeDefaultDraft(specId);
  try {
    let raw = localStorage.getItem(`toolkit:doc:${specId}`);
    if (!raw) {
      // One-time migration from the lk:doc: draft prefix.
      const legacy = localStorage.getItem(`lk:doc:${specId}`);
      if (legacy) {
        try { localStorage.setItem(`toolkit:doc:${specId}`, legacy); localStorage.removeItem(`lk:doc:${specId}`); } catch { /* quota */ }
        raw = legacy;
      }
    }
    if (raw) {
      const parsed = JSON.parse(raw) as Partial<InvoiceDraft>;
      if (parsed && Array.isArray(parsed.items) && parsed.items.length > 0) {
        return { ...makeDefaultDraft(specId), ...parsed };
      }
    }
  } catch {
    /* ignore storage failures */
  }
  return makeDefaultDraft(specId);
}

function InvoiceGeneratorSurface({ spec, input, result, status, error, setInput, run, download, t: translate }: FeatureSurfaceProps) {
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const docMeta = DOC_TITLES[spec.id] ?? DOC_TITLES["invoice-generator"];
  const [saved, setSaved] = useState<{ id: string; draft: InvoiceDraft } | null>(null);
  const [draft, setDraft] = useState<InvoiceDraft>(() => loadSavedDraft(spec.id));

  useEffect(() => {
    setDraft(loadSavedDraft(spec.id));
  }, [spec.id]);

  // Persist locally per tool id and keep ToolWorkspace options synchronized.
  useEffect(() => {
    try {
      localStorage.setItem(`toolkit:doc:${spec.id}`, JSON.stringify(draft));
      setSaved({ id: spec.id, draft });
    } catch {
      setSaved(null);
    }
    const first = draft.items[0];
    setInput({
      options: {
        ...(input.options ?? {}),
        kind: spec.preset?.kind ?? spec.id,
        number: draft.number,
        date: draft.date,
        dueDate: draft.dueDate,
        currency: draft.currency,
        from: draft.from,
        to: draft.to,
        items: draft.items,
        description: first?.description ?? "Services",
        hours: first?.quantity ?? 1,
        rate: first?.rate ?? 0,
        taxRate: draft.taxRate,
        discount: draft.discount,
        notes: draft.notes,
      },
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [draft, spec.id]);

  const summary = useMemo(() => {
    const subtotal = draft.items.reduce((sum, item) => sum + item.quantity * item.rate, 0);
    const discountAmt = (subtotal * draft.discount) / 100;
    const itemTax = draft.items.reduce((sum, item) => sum + (item.quantity * item.rate * item.taxPercent) / 100, 0);
    const taxAmt = ((subtotal - discountAmt) * draft.taxRate) / 100 + itemTax;
    const total = subtotal - discountAmt + taxAmt;
    return { subtotal, discountAmt, taxAmt, total };
  }, [draft]);

  const updateItem = (index: number, patch: Partial<LineItem>) => {
    setDraft((d) => ({
      ...d,
      items: d.items.map((item, i) => (i === index ? { ...item, ...patch } : item)),
    }));
  };

  const addItem = () => {
    setDraft((d) => ({
      ...d,
      items: [...d.items, { description: "Line item", quantity: 1, rate: docMeta.showPrices ? 100 : 0, taxPercent: 0 }],
    }));
  };

  const removeItem = (index: number) => {
    setDraft((d) => ({
      ...d,
      items: d.items.length > 1 ? d.items.filter((_, i) => i !== index) : d.items,
    }));
  };

  const resetDraft = () => {
    const fresh = makeDefaultDraft(spec.id);
    setDraft(fresh);
  };

  const fmtMoney = (n: number) => `${draft.currency} ${n.toFixed(2)}`;

  return (
    <section className="feature-surface invoice-generator" aria-label={t("tool.invoice.studioLabel")}>
      {/* Top Action Bar */}
      <div className="pane" style={{ minHeight: "auto", padding: "12px 16px" }}>
        <div className="pane__actions" style={{ marginTop: 0 }}>
          <span className="micro">{t(docMeta.title)}{saved?.id === spec.id && saved.draft === draft && <> · {t("tool.invoice.draftAutoSaved")}</>}</span>
          <span style={{ marginLeft: "auto", display: "inline-flex", flexWrap: "wrap", gap: 8 }}>
            <button type="button" className="btn btn--quiet btn--sm" onClick={resetDraft}>
              <FilePlus2 size={14} /> {t("tool.invoice.new")}
            </button>
            <button type="button" className="btn btn--quiet btn--sm" onClick={() => window.print()}>
              <Printer size={14} /> {t("tool.invoice.print")}
            </button>
            <button type="button" className="btn btn--primary btn--sm" disabled={status === "running"} onClick={run}>
              {t("tool.invoice.generatePdf")}
            </button>
            {result?.files?.[0] && (
              <button type="button" className="btn btn--quiet btn--sm" onClick={() => download(0)}>
                <Download size={14} /> {t("tool.invoice.downloadPdf")}
              </button>
            )}
          </span>
        </div>
      </div>

      {error && (
        <div className="output-error card">
          <strong>{t("tool.invoice.pdfFailed")}</strong>
          <p className="muted">{error}</p>
        </div>
      )}

      <div className="surface-grid">
        {/* Left: Form & Line Items */}
        <div className="pane" style={{ gap: 14 }}>
          <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit, minmax(130px, 1fr))", gap: 10 }}>
            <label className="option-field">
              <span className="option-label">{t("tool.invoice.docNo")}</span>
              <input type="text" className="field tnum" value={draft.number} onChange={(e) => setDraft({ ...draft, number: e.target.value })} />
            </label>
            <label className="option-field">
              <span className="option-label">{t("tool.invoice.date")}</span>
              <input type="date" className="field tnum" value={draft.date} onChange={(e) => setDraft({ ...draft, date: e.target.value })} />
            </label>
            <label className="option-field">
              <span className="option-label">{t("tool.invoice.dueDate")}</span>
              <input type="date" className="field tnum" value={draft.dueDate} onChange={(e) => setDraft({ ...draft, dueDate: e.target.value })} />
            </label>
            <label className="option-field">
              <span className="option-label">{t("tool.invoice.currency")}</span>
              <select className="field" value={draft.currency} onChange={(e) => setDraft({ ...draft, currency: e.target.value })}>
                {CURRENCIES.map((c) => <option key={c} value={c}>{c}</option>)}
              </select>
            </label>
          </div>

          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
            <label className="option-field">
              <span className="option-label">{t("tool.invoice.from")}</span>
              <textarea className="field" rows={3} style={{ minHeight: 82 }} value={draft.from} onChange={(e) => setDraft({ ...draft, from: e.target.value })} />
            </label>
            <label className="option-field">
              <span className="option-label">{docMeta.showPrices ? t("tool.invoice.billTo") : t("tool.invoice.shipTo")}</span>
              <textarea className="field" rows={3} style={{ minHeight: 82 }} value={draft.to} onChange={(e) => setDraft({ ...draft, to: e.target.value })} />
            </label>
          </div>

          {/* Line Items */}
          <div style={{ display: "grid", gap: 8 }}>
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
              <span className="option-label">{t("tool.invoice.lineItems")}</span>
              <button type="button" className="btn btn--quiet btn--sm" onClick={addItem}>
                <Plus size={14} /> {t("tool.invoice.addItem")}
              </button>
            </div>

            <div style={{ display: "grid", gap: 8 }}>
              {draft.items.map((item, idx) => (
                <div
                  key={idx}
                  className="card"
                  style={{
                    padding: 10,
                    display: "grid",
                    gridTemplateColumns: docMeta.showPrices ? "minmax(120px, 1.8fr) 68px 88px 68px 34px" : "1fr 84px 34px",
                    gap: 8,
                    alignItems: "center",
                    background: "var(--card-2)",
                  }}
                >
                  <input
                    type="text"
                    className="field"
                    aria-label={t("tool.invoice.description")}
                    placeholder={t("tool.invoice.description")}
                    value={item.description}
                    onChange={(e) => updateItem(idx, { description: e.target.value })}
                  />
                  <input
                    type="number"
                    className="field tnum"
                    aria-label={t("tool.invoice.quantity")}
                    min={0}
                    step={0.5}
                    value={item.quantity}
                    onChange={(e) => updateItem(idx, { quantity: Number(e.target.value) || 0 })}
                  />
                  {docMeta.showPrices && (
                    <>
                      <input
                        type="number"
                        className="field tnum"
                        aria-label={t("tool.invoice.rate")}
                        min={0}
                        step={0.01}
                        value={item.rate}
                        onChange={(e) => updateItem(idx, { rate: Number(e.target.value) || 0 })}
                      />
                      <input
                        type="number"
                        className="field tnum"
                        aria-label={t("tool.invoice.taxPercentField")}
                        min={0}
                        max={100}
                        step={0.5}
                        value={item.taxPercent}
                        onChange={(e) => updateItem(idx, { taxPercent: Number(e.target.value) || 0 })}
                      />
                    </>
                  )}
                  <button
                    type="button"
                    className="icon-btn"
                    style={{ width: 34, height: 34 }}
                    aria-label={t("tool.invoice.removeLineItem")}
                    onClick={() => removeItem(idx)}
                  >
                    <Trash2 size={14} />
                  </button>
                </div>
              ))}
            </div>
          </div>

          {docMeta.showPrices && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field">
                <span className="option-label">{t("tool.invoice.documentTax")}</span>
                <input type="number" className="field tnum" min={0} max={100} step={0.5} value={draft.taxRate}
                  onChange={(e) => setDraft({ ...draft, taxRate: Number(e.target.value) || 0 })} />
              </label>
              <label className="option-field">
                <span className="option-label">{t("tool.invoice.discount")}</span>
                <input type="number" className="field tnum" min={0} max={100} step={0.5} value={draft.discount}
                  onChange={(e) => setDraft({ ...draft, discount: Number(e.target.value) || 0 })} />
              </label>
            </div>
          )}

          <label className="option-field">
            <span className="option-label">{t("tool.invoice.notes")}</span>
            <textarea className="field" rows={2} style={{ minHeight: 68 }} value={draft.notes}
              onChange={(e) => setDraft({ ...draft, notes: e.target.value })} />
          </label>
        </div>

        {/* Right: Live Formatted Document Preview */}
        <div className="pane pane--output" aria-live="polite">
          <div className="pane__head">
            <div>
              <span className="micro">{t("tool.invoice.livePreview")}</span>
              <strong>{t(docMeta.title)} {draft.number}</strong>
            </div>
            {docMeta.showPrices && <span className="chip tnum">{fmtMoney(summary.total)}</span>}
          </div>

          <div
            className="card"
            style={{
              padding: 22,
              background: "#ffffff",
              color: "#1d1c1a",
              borderTop: "5px solid #1f5a6b",
              display: "grid",
              gap: 16,
              fontSize: 13,
            }}
          >
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
              <div>
                <h3 style={{ fontSize: 20, fontWeight: 700, color: "#1f5a6b", letterSpacing: "-0.02em" }}>
                  {t(docMeta.title).toUpperCase()}
                </h3>
                <p className="tnum" style={{ color: "#5e5b55", fontSize: 12 }}>#{draft.number}</p>
              </div>
              <div style={{ textAlign: "right", fontSize: 12, color: "#5e5b55" }} className="tnum">
                <div>{t("tool.invoice.issued")} {draft.date || "—"}</div>
                {draft.dueDate && <div>{t("tool.invoice.due")} {draft.dueDate}</div>}
              </div>
            </div>

            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12, fontSize: 12 }}>
              <div>
                <div style={{ fontWeight: 700, fontSize: 10, letterSpacing: "0.08em", color: "#1f5a6b" }}>{t("tool.invoice.from").toUpperCase()}</div>
                <div style={{ whiteSpace: "pre-line", marginTop: 4 }}>{draft.from}</div>
              </div>
              <div>
                <div style={{ fontWeight: 700, fontSize: 10, letterSpacing: "0.08em", color: "#1f5a6b" }}>
                  {docMeta.showPrices ? t("tool.invoice.billTo").toUpperCase() : t("tool.invoice.shipTo").toUpperCase()}
                </div>
                <div style={{ whiteSpace: "pre-line", marginTop: 4 }}>{draft.to}</div>
              </div>
            </div>

            <table style={{ width: "100%", borderCollapse: "collapse", fontSize: 12 }}>
              <thead>
                <tr style={{ background: "#f3f1ec", textAlign: "left" }}>
                  <th style={{ padding: "7px 8px" }}>{t("tool.invoice.description")}</th>
                  <th style={{ padding: "7px 8px", textAlign: "right" }}>{t("tool.invoice.qty")}</th>
                  {docMeta.showPrices && (
                    <>
                      <th style={{ padding: "7px 8px", textAlign: "right" }}>{t("tool.invoice.rate")}</th>
                      <th style={{ padding: "7px 8px", textAlign: "right" }}>{t("tool.invoice.amount")}</th>
                    </>
                  )}
                </tr>
              </thead>
              <tbody>
                {draft.items.map((item, i) => (
                  <tr key={i} style={{ borderBottom: "1px solid #e7e4dc" }}>
                    <td style={{ padding: "7px 8px" }}>{item.description || t("tool.invoice.item")}</td>
                    <td style={{ padding: "7px 8px", textAlign: "right" }} className="tnum">{item.quantity}</td>
                    {docMeta.showPrices && (
                      <>
                        <td style={{ padding: "7px 8px", textAlign: "right" }} className="tnum">{fmtMoney(item.rate)}</td>
                        <td style={{ padding: "7px 8px", textAlign: "right" }} className="tnum">{fmtMoney(item.quantity * item.rate)}</td>
                      </>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>

            {docMeta.showPrices && (
              <div style={{ display: "grid", justifyContent: "end", gap: 4, fontSize: 12 }} className="tnum">
                <div style={{ display: "flex", justifyContent: "space-between", gap: 24 }}>
                  <span style={{ color: "#5e5b55" }}>{t("tool.invoice.subtotal")}</span>
                  <span>{fmtMoney(summary.subtotal)}</span>
                </div>
                {draft.discount > 0 && (
                  <div style={{ display: "flex", justifyContent: "space-between", gap: 24 }}>
                    <span style={{ color: "#5e5b55" }}>{t("tool.invoice.discountPercent", { percent: draft.discount })}</span>
                    <span>-{fmtMoney(summary.discountAmt)}</span>
                  </div>
                )}
                <div style={{ display: "flex", justifyContent: "space-between", gap: 24 }}>
                  <span style={{ color: "#5e5b55" }}>{t("tool.invoice.tax")}</span>
                  <span>{fmtMoney(summary.taxAmt)}</span>
                </div>
                <div style={{ display: "flex", justifyContent: "space-between", gap: 24, fontWeight: 700, fontSize: 15, color: "#1f5a6b", borderTop: "1px solid #d7d2c7", paddingTop: 6 }}>
                  <span>{t("common.total")}</span>
                  <span>{fmtMoney(summary.total)}</span>
                </div>
              </div>
            )}

            {draft.notes && (
              <div style={{ borderTop: "1px solid #e7e4dc", paddingTop: 10, fontSize: 12, color: "#5e5b55" }}>
                <strong style={{ display: "block", fontSize: 10, letterSpacing: "0.08em", color: "#1f5a6b", marginBottom: 2 }}>{t("tool.invoice.notes").toUpperCase()}</strong>
                {draft.notes}
              </div>
            )}
          </div>
        </div>
      </div>
    </section>
  );
}

(InvoiceGeneratorSurface as FeatureSurface).managesOptions = true;
export default InvoiceGeneratorSurface;
