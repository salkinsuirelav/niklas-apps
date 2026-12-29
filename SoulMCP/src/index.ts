// index.ts – Einstieg des Soul-MCP-Servers (Cloudflare Worker)
//
//   /mcp        → hier spricht Claude mit Soul (nur mit gültigem Token)
//   /authorize  → Anmeldeseite (authorize.ts)
//   Rest        → OAuth-Technik der Bibliothek

import { OAuthProvider } from "@cloudflare/workers-oauth-provider";
import { createMcpHandler } from "@modelcontextprotocol/server";
import { authorize, type Env, type Props } from "./authorize";
import { Firestore } from "./firebase";
import { createSoulServer } from "./tools";

export const SCOPES = { read: "soul:read", write: "soul:write" };

interface ApiContext extends ExecutionContext {
  props: Props;
  auth: { scope: string[] };
}

const api = {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const { props, auth } = ctx as unknown as ApiContext;
    if (!auth.scope.includes(SCOPES.read)) return new Response("Scope soul:read fehlt", { status: 403 });
    const db = new Firestore(env, props.uid, props.refreshToken);
    const handler = createMcpHandler(() => createSoulServer(db, { timeZone: env.TIMEZONE, canWrite: auth.scope.includes(SCOPES.write) }), {
      responseMode: "json",
      maxRequestBodySize: 256 * 1024,
      onerror: (e) => console.error("mcp", e.message),
    });
    return handler.fetch(request);
  },
};

const site = {
  async fetch(request: Request, env: Env): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname === "/authorize") return authorize(request, env);
    if (pathname === "/") return new Response("Soul MCP läuft. In Claude als Connector eintragen: diese Adresse + /mcp\n");
    return new Response("Nicht gefunden", { status: 404 });
  },
};

// Die eigene Adresse steht erst nach dem Deploy fest, deshalb aus der Anfrage ableiten.
const providers = new Map<string, OAuthProvider<Env>>();

function provider(origin: string): OAuthProvider<Env> {
  let p = providers.get(origin);
  if (!p) {
    p = new OAuthProvider<Env>({
      apiRoute: "/mcp",
      apiHandler: api,
      defaultHandler: site,
      authorizeEndpoint: "/authorize",
      tokenEndpoint: "/oauth/token",
      scopesSupported: [SCOPES.read, SCOPES.write, "offline_access"],
      requiredScopes: [SCOPES.read, SCOPES.write],
      resourceMetadata: { resource: `${origin}/mcp`, authorization_servers: [origin], resource_name: "Soul" },
      // Claude weist sich über sein öffentliches Metadaten-Dokument aus, eine offene Registrierung ist nicht nötig
      clientIdMetadataDocumentEnabled: true,
      // Neu anmelden erst, wenn 90 Tage lang nichts passiert ist
      refreshTokenIdleTTL: 90 * 24 * 60 * 60,
    });
    providers.set(origin, p);
  }
  return p;
}

export default {
  fetch(request: Request, env: Env, ctx: ExecutionContext) {
    return provider(new URL(request.url).origin).fetch(request, env, ctx);
  },
} satisfies ExportedHandler<Env>;
