// firebase.ts – Anmeldung und Firestore über die REST-Schnittstelle.
//
// Der Server arbeitet als DU (dein Soul-Konto), nicht mit einem Admin-Schlüssel:
// Die Firestore-Regeln gelten also genauso wie in der App.

import type { Doc } from "./model";

export interface FirebaseEnv {
  FIREBASE_PROJECT: string;
  FIREBASE_API_KEY: string;
}

/** Fehler, dessen Text Claude (und damit Niklas) sehen darf */
export class SoulError extends Error {}

async function errorCode(res: Response): Promise<string> {
  const body = (await res.json().catch(() => null)) as { error?: { message?: string } } | null;
  return body?.error?.message ?? `HTTP ${res.status}`;
}

/** E-Mail + Passwort gegen ein Refresh-Token tauschen. Das Passwort wird nirgends gespeichert. */
export async function signIn(env: FirebaseEnv, email: string, password: string): Promise<{ uid: string; refreshToken: string }> {
  const res = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${env.FIREBASE_API_KEY}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  if (!res.ok) {
    const code = await errorCode(res);
    if (/^(INVALID_LOGIN_CREDENTIALS|INVALID_PASSWORD|EMAIL_NOT_FOUND|INVALID_EMAIL|MISSING_PASSWORD)/.test(code)) {
      throw new SoulError("E-Mail oder Passwort stimmt nicht.");
    }
    if (code.startsWith("TOO_MANY_ATTEMPTS")) throw new SoulError("Zu viele Versuche. Warte ein paar Minuten.");
    console.error("signIn", code);
    throw new SoulError("Firebase hat die Anmeldung abgelehnt. Stimmt der FIREBASE_API_KEY?");
  }
  const d = (await res.json()) as { localId: string; refreshToken: string };
  return { uid: d.localId, refreshToken: d.refreshToken };
}

// ID-Token gelten eine Stunde. Solange der Worker lebt, denselben weiterverwenden.
const idTokens = new Map<string, { token: string; until: number }>();

async function idToken(env: FirebaseEnv, refreshToken: string): Promise<string> {
  const hit = idTokens.get(refreshToken);
  if (hit && hit.until > Date.now()) return hit.token;
  const res = await fetch(`https://securetoken.googleapis.com/v1/token?key=${env.FIREBASE_API_KEY}`, {
    method: "POST",
    body: new URLSearchParams({ grant_type: "refresh_token", refresh_token: refreshToken }),
  });
  if (!res.ok) {
    console.error("idToken", await errorCode(res));
    throw new SoulError("Die Anmeldung bei Soul ist abgelaufen. Bitte den Soul-Connector in Claude trennen und neu verbinden.");
  }
  const d = (await res.json()) as { id_token: string; expires_in: string };
  if (idTokens.size > 50) idTokens.clear();
  idTokens.set(refreshToken, { token: d.id_token, until: Date.now() + (Number(d.expires_in) - 300) * 1000 });
  return d.id_token;
}

// --- Firestore-Werte ↔ JavaScript ---

type Value = Record<string, unknown>;

export function encode(v: unknown): Value {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === "string") return { stringValue: v };
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number") return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(encode) } };
  return { mapValue: { fields: encodeFields(v as Record<string, unknown>) } };
}
const encodeFields = (o: Record<string, unknown>) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, encode(v)]));

export function decode(v: Value): unknown {
  if ("stringValue" in v) return v.stringValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return Number(v.doubleValue);
  if ("booleanValue" in v) return v.booleanValue;
  if ("arrayValue" in v) return ((v.arrayValue as { values?: Value[] }).values ?? []).map(decode);
  if ("mapValue" in v) return decodeFields((v.mapValue as { fields?: Record<string, Value> }).fields ?? {});
  return null;
}
const decodeFields = (f: Record<string, Value>) => Object.fromEntries(Object.entries(f).map(([k, v]) => [k, decode(v)]));

interface RawDoc { name: string; fields?: Record<string, Value> }
const toDoc = (d: RawDoc): Doc => ({ ...decodeFields(d.fields ?? {}), id: d.name.slice(d.name.lastIndexOf("/") + 1) });

export type Filter = [field: string, op: "EQUAL" | "IN" | "GREATER_THAN_OR_EQUAL" | "LESS_THAN_OR_EQUAL", value: unknown];

/** Nur diese Sammlungen kann der Server überhaupt anfassen. Kein Ändern, kein Löschen. */
export type Collection = "tasks" | "projects";

export class Firestore {
  constructor(private env: FirebaseEnv, private uid: string, private refreshToken: string) {}

  private async request(path: string, init: RequestInit = {}): Promise<Response> {
    const base = `https://firestore.googleapis.com/v1/projects/${this.env.FIREBASE_PROJECT}/databases/(default)/documents/users/${encodeURIComponent(this.uid)}`;
    const headers = { Authorization: `Bearer ${await idToken(this.env, this.refreshToken)}`, "Content-Type": "application/json" };
    return fetch(base + path, { ...init, headers });
  }

  private async fail(what: string, res: Response): Promise<never> {
    console.error(what, res.status, await errorCode(res));
    if (res.status === 403) throw new SoulError("Firebase verweigert den Zugriff (Firestore-Regeln).");
    if (res.status === 429) throw new SoulError("Das Firebase-Tageslimit ist erreicht. Später nochmal versuchen.");
    throw new SoulError("Soul-Daten sind gerade nicht erreichbar. Später nochmal versuchen.");
  }

  /** Nur Filter auf EIN Feld verwenden – dafür braucht Firestore keinen eigenen Index. */
  async query(from: Collection, filters: Filter[], select: string[]): Promise<Doc[]> {
    const parts = filters.map(([field, op, value]) => ({ fieldFilter: { field: { fieldPath: field }, op, value: encode(value) } }));
    const where = parts.length > 1 ? { compositeFilter: { op: "AND", filters: parts } } : parts[0];
    const res = await this.request(":runQuery", {
      method: "POST",
      body: JSON.stringify({
        structuredQuery: { from: [{ collectionId: from }], select: { fields: select.map((fieldPath) => ({ fieldPath })) }, ...(where && { where }) },
      }),
    });
    if (!res.ok) return this.fail(`query ${from}`, res);
    const rows = (await res.json()) as { document?: RawDoc }[];
    return rows.flatMap((r) => (r.document ? [toDoc(r.document)] : []));
  }

  async get(from: Collection, id: string): Promise<Doc | null> {
    const res = await this.request(`/${from}/${encodeURIComponent(id)}`);
    if (res.status === 404) return null;
    if (!res.ok) return this.fail(`get ${from}`, res);
    return toDoc((await res.json()) as RawDoc);
  }

  /** Neues Dokument. Existiert die ID schon, lehnt Firestore ab – überschreiben ist so unmöglich. */
  async create(into: Collection, doc: Doc): Promise<void> {
    const res = await this.request(`/${into}?documentId=${encodeURIComponent(doc.id)}`, {
      method: "POST",
      body: JSON.stringify({ fields: encodeFields(doc) }),
    });
    if (!res.ok) return this.fail(`create ${into}`, res);
  }
}
