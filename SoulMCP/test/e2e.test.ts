// Kompletter Ablauf wie mit Claude: Verbindung ohne Token → Login → Token → Tools.
// Firebase und das Metadaten-Dokument von Claude sind nachgebaut, sonst läuft der echte Server.

import { Client, StreamableHTTPClientTransport } from "@modelcontextprotocol/client";
import { env, exports } from "cloudflare:workers";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { addDays, today } from "../src/dates";
import { decode, encode } from "../src/firebase";

const ORIGIN = "https://soul-mcp.example.workers.dev";
const CLIENT_ID = "https://claude.ai/oauth/test-client-metadata";
const CALLBACK = "https://claude.ai/api/mcp/auth_callback";
const worker = (exports as unknown as { default: { fetch: typeof fetch } }).default;

type Data = Record<string, unknown>;
let db: Record<string, Record<string, Data>>;
let requests: { method: string; url: string }[];
let redirectUris: string[];

function matches(d: Data, where: any): boolean {
  if (!where) return true;
  if (where.compositeFilter) return where.compositeFilter.filters.every((f: any) => matches(d, f));
  const { field, op, value } = where.fieldFilter;
  const a = d[field.fieldPath] as any, b = decode(value) as any;
  if (op === "EQUAL") return a === b;
  if (op === "IN") return b.includes(a);
  if (typeof a !== typeof b) return false;
  return op === "GREATER_THAN_OR_EQUAL" ? a >= b : a <= b;
}

const raw = (col: string, id: string, d: Data) => ({
  name: `projects/p/databases/(default)/documents/users/u1/${col}/${id}`,
  fields: (encode(d) as any).mapValue.fields,
});

async function fakeInternet(input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
  const req = new Request(input as RequestInfo, init);
  const url = new URL(req.url);
  requests.push({ method: req.method, url: req.url });
  if (req.url === CLIENT_ID) {
    return Response.json({ client_id: CLIENT_ID, client_name: "Claude", redirect_uris: redirectUris, token_endpoint_auth_method: "none" });
  }
  if (url.hostname === "identitytoolkit.googleapis.com") {
    const { password } = (await req.json()) as { password: string };
    if (password !== "richtig") return Response.json({ error: { message: "INVALID_LOGIN_CREDENTIALS" } }, { status: 400 });
    return Response.json({ localId: "u1", refreshToken: "refresh-1" });
  }
  if (url.hostname === "securetoken.googleapis.com") return Response.json({ id_token: "id-1", expires_in: "3600" });
  if (url.hostname === "firestore.googleapis.com") {
    if (req.headers.get("Authorization") !== "Bearer id-1") return Response.json({ error: { message: "nope" } }, { status: 401 });
    const base = "/v1/projects/tasks-8ea15/databases/(default)/documents/users/u1";
    const path = decodeURI(url.pathname);
    if (!path.startsWith(base)) return Response.json({}, { status: 403 });
    const rest = path.slice(base.length);
    if (rest === ":runQuery") {
      const { structuredQuery: q } = (await req.json()) as any;
      const col = q.from[0].collectionId;
      return Response.json(Object.entries(db[col] ?? {}).filter(([, d]) => matches(d, q.where)).map(([id, d]) => ({ document: raw(col, id, d) })));
    }
    const [, col, id] = rest.split("/");
    if (req.method === "POST") {
      const newId = url.searchParams.get("documentId")!;
      if (db[col!]![newId]) return Response.json({ error: { message: "exists" } }, { status: 409 });
      db[col!]![newId] = decode({ mapValue: await req.json() }) as Data;
      return Response.json({});
    }
    const d = db[col!]?.[id!];
    return d ? Response.json(raw(col!, id!, d)) : Response.json({ error: { message: "not found" } }, { status: 404 });
  }
  throw new Error(`Unerwarteter Aufruf: ${req.url}`);
}

const T = today("Asia/Seoul");

beforeEach(() => {
  requests = [];
  redirectUris = [CALLBACK];
  const base = { status: "todo", notes: "", repeat: "", time: null, kind: "", projectId: null };
  db = {
    projects: { p1: { name: "Umzug", goal: "Fertig werden", archived: false, createdAt: 1 }, p2: { name: "Alt", archived: true, createdAt: 2 } },
    tasks: {
      heute: { ...base, title: "Heute dran", date: T, projectId: "p1" },
      alt: { ...base, title: "Überfällig", date: addDays(T, -3) },
      serie: { ...base, title: "Koreanisch", date: addDays(T, -7), time: "18:00", kind: "event", repeat: "daily", duration: 45 },
      eingang: { ...base, title: "Irgendwann", date: null, notes: "n".repeat(500) },
      fertig: { ...base, title: "Erledigt", date: addDays(T, -1), status: "done" },
    },
  };
  vi.stubGlobal("fetch", fakeInternet);
});
afterEach(() => vi.unstubAllGlobals());

const b64 = (b: ArrayBuffer) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=/g, "");
const VERIFIER = "v".repeat(64);

async function authorizeUrl(redirectUri = CALLBACK) {
  const challenge = b64(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(VERIFIER)));
  return `${ORIGIN}/authorize?${new URLSearchParams({
    response_type: "code", client_id: CLIENT_ID, redirect_uri: redirectUri, state: "s1",
    scope: "soul:read soul:write offline_access", code_challenge: challenge, code_challenge_method: "S256", resource: `${ORIGIN}/mcp`,
  })}`;
}

async function openLogin() {
  const res = await worker.fetch(await authorizeUrl());
  const html = await res.text();
  return {
    res, html,
    cookie: (res.headers.get("Set-Cookie") ?? "").split(";")[0]!,
    handle: /name="handle" value="([^"]+)"/.exec(html)?.[1] ?? "",
  };
}

const submit = (cookie: string, fields: Record<string, string>) =>
  worker.fetch(`${ORIGIN}/authorize`, { method: "POST", redirect: "manual", headers: { Cookie: cookie }, body: new URLSearchParams(fields) });

async function token(): Promise<{ access_token: string; refresh_token: string }> {
  const { cookie, handle } = await openLogin();
  const res = await submit(cookie, { handle, client: "claude.ai", email: "a@b.de", password: "richtig", decision: "approve" });
  expect(res.status).toBe(302);
  const to = new URL(res.headers.get("Location")!);
  expect(to.origin + to.pathname).toBe(CALLBACK);
  expect(to.searchParams.get("state")).toBe("s1");
  const t = await worker.fetch(`${ORIGIN}/oauth/token`, {
    method: "POST",
    body: new URLSearchParams({ grant_type: "authorization_code", code: to.searchParams.get("code")!, client_id: CLIENT_ID, redirect_uri: CALLBACK, code_verifier: VERIFIER, resource: `${ORIGIN}/mcp` }),
  });
  expect(t.status).toBe(200);
  return t.json();
}

async function connect() {
  const { access_token } = await token();
  const client = new Client({ name: "test", version: "1" });
  await client.connect(new StreamableHTTPClientTransport(new URL(`${ORIGIN}/mcp`), {
    fetch: (u, i) => worker.fetch(u as string, i as RequestInit),
    requestInit: { headers: { Authorization: `Bearer ${access_token}` } },
  }));
  const call = async (name: string, args: Record<string, unknown> = {}) => {
    const r = await client.callTool({ name, arguments: args });
    const text = (r.content as { text: string }[])[0]!.text;
    return { error: r.isError === true, text, data: r.isError ? null : JSON.parse(text) };
  };
  return { client, call };
}

describe("Anmeldung", () => {
  it("weist Anfragen ohne Token ab und zeigt Claude den Weg zur Anmeldung", async () => {
    const res = await worker.fetch(`${ORIGIN}/mcp`, { method: "POST", body: "{}" });
    expect(res.status).toBe(401);
    expect(res.headers.get("WWW-Authenticate")).toContain(`${ORIGIN}/.well-known/oauth-protected-resource/mcp`);
    const resource = (await (await worker.fetch(`${ORIGIN}/.well-known/oauth-protected-resource/mcp`)).json()) as any;
    expect(resource).toMatchObject({ resource: `${ORIGIN}/mcp`, authorization_servers: [ORIGIN] });
    const meta = (await (await worker.fetch(`${ORIGIN}/.well-known/oauth-authorization-server`)).json()) as any;
    expect(meta.client_id_metadata_document_supported).toBe(true);
    expect(meta.token_endpoint_auth_methods_supported).toContain("none");
    expect(meta.code_challenge_methods_supported).toContain("S256");
    expect(meta.registration_endpoint).toBeUndefined();
  });

  it("lässt nach falschem Passwort einen neuen Versuch zu", async () => {
    const { res, html, cookie, handle } = await openLogin();
    expect(res.status).toBe(200);
    expect(res.headers.get("X-Frame-Options")).toBe("DENY");
    expect(html).toContain("claude.ai");
    const bad = await submit(cookie, { handle, client: "claude.ai", email: "a@b.de", password: "falsch", decision: "approve" });
    expect(bad.status).toBe(401);
    expect(await bad.text()).toContain("stimmt nicht");
    const good = await submit(cookie, { handle, client: "claude.ai", email: "a@b.de", password: "richtig", decision: "approve" });
    expect(good.status).toBe(302);
  });

  it("lehnt Formulare aus einem fremden Browser ab", async () => {
    const { handle } = await openLogin();
    const res = await submit("", { handle, email: "a@b.de", password: "richtig", decision: "approve" });
    expect(res.status).toBe(400);
  });

  it("gibt Zugriff nur an Claude weiter", async () => {
    redirectUris = ["https://evil.example/cb"];
    const res = await worker.fetch(await authorizeUrl("https://evil.example/cb"), { redirect: "manual" });
    expect([400, 403]).toContain(res.status);
    expect(await res.text()).not.toContain("password");
  });

  it("speichert Firebase-Token nicht im Klartext", async () => {
    await token();
    const kv = (env as unknown as { OAUTH_KV: KVNamespace }).OAUTH_KV;
    for (const { name } of (await kv.list()).keys) {
      const v = await kv.get(name);
      expect(v).not.toContain("refresh-1");
      expect(v).not.toContain("richtig");
    }
  });
});

describe("Tools", () => {
  it("bietet nur Lesen und Anlegen an", async () => {
    const { client } = await connect();
    expect((await client.listTools()).tools.map((t) => t.name).sort()).toEqual([
      "create_event", "create_project", "create_task", "get_item", "get_schedule", "list_projects", "list_tasks",
    ]);
  });

  it("zeigt den heutigen Tag mit Serien und Überfälligem", async () => {
    const { call } = await connect();
    const { data } = await call("get_schedule");
    expect(data.heute).toBe(T);
    expect(data.events.items).toMatchObject([{ id: "serie", date: T, time: "18:00", duration_minutes: 45 }]);
    expect(data.tasks.items).toMatchObject([{ id: "heute", project: "Umzug" }]);
    expect(data.overdue.items.map((t: any) => t.id)).toEqual(["alt"]);
  });

  it("filtert Aufgaben und öffnet Einträge", async () => {
    const { call } = await connect();
    const ids = async (a: Record<string, unknown>) => (await call("list_tasks", a)).data.tasks.items.map((t: any) => t.id);
    expect(await ids({})).toEqual(["alt", "heute", "eingang"]);
    expect(await ids({ when: "no_date" })).toEqual(["eingang"]);
    expect(await ids({ project: "umzug" })).toEqual(["heute"]);
    expect(await ids({ search: "ÜBERF" })).toEqual(["alt"]);
    expect((await call("get_item", { id: "eingang" })).data.notes).toHaveLength(500);
    expect((await call("get_item", { id: "weg" })).error).toBe(true);
  });

  it("legt Aufgabe, Termin und Projekt im Format der App an", async () => {
    const { call } = await connect();
    const e = await call("create_event", { title: "Zahnarzt", date: "2027-01-08", time: "10:00", duration_minutes: 30 });
    expect(e.data).toMatchObject({ created: "event", weekday: "Freitag" });
    expect(db.tasks![e.data.id]).toMatchObject({
      id: e.data.id, title: "Zahnarzt", notes: "", projectId: null, date: "2027-01-08", time: "10:00", duration: 30,
      priority: "", status: "todo", repeat: "", remind: null, doneAt: null, ai: false, kind: "event",
    });
    const t = await call("create_task", { title: "Kartons", project: "Umzug" });
    expect(db.tasks![t.data.id]).toMatchObject({ kind: "", projectId: "p1", date: null, time: null });
    const p = await call("create_project", { name: "Neu", goal: "Ziel" });
    expect(db.projects![p.data.id]).toMatchObject({ name: "Neu", goal: "Ziel", archived: false, icon: null });
    expect((await call("list_projects")).data.projects).toMatchObject([{ id: "p1", open_tasks: 2 }, { name: "Neu" }]);
  });

  it("weist Unsinn ab, ohne etwas zu schreiben", async () => {
    const { call } = await connect();
    const before = JSON.stringify(db);
    for (const [name, args] of [
      ["create_event", { title: "X", date: "2027-02-30", time: "10:00" }],
      ["create_event", { title: "X", date: "2027-01-08", time: "25:00" }],
      ["create_task", { title: "X", time: "10:00" }],
      ["create_task", { title: "X", project: "Gibt es nicht" }],
      ["create_task", { title: "X", project: "Alt" }],
      ["create_project", { name: "umzug" }],
    ] as const) {
      const r = await call(name, args).catch(() => ({ error: true }));
      expect(r.error, `${name} ${JSON.stringify(args)}`).toBe(true);
    }
    expect(JSON.stringify(db)).toBe(before);
    expect(requests.some((r) => ["PATCH", "PUT", "DELETE"].includes(r.method))).toBe(false);
  });
});
