// authorize.ts – die Anmeldeseite, die sich öffnet, wenn du Soul in Claude verbindest

import { AuthorizationError, type AuthRequest, CimdFetchError, type OAuthHelpers } from "@cloudflare/workers-oauth-provider";
import { type FirebaseEnv, signIn, SoulError } from "./firebase";

export interface Env extends FirebaseEnv {
  OAUTH_KV: KVNamespace;
  OAUTH_PROVIDER: OAuthHelpers;
  TIMEZONE: string;
}

/** Was verschlüsselt an der Anmeldung hängt. Entschlüsseln kann es nur, wer das Token von Claude besitzt. */
export interface Props {
  uid: string;
  refreshToken: string;
}

/**
 * Nur dorthin gehen Zugriffstoken. Sonst könnte dir jemand einen Link auf diese Seite schicken,
 * der nach dem Login den Zugriff an eine fremde App weitergibt.
 */
const ALLOWED_REDIRECTS = new Set(["https://claude.ai/api/mcp/auth_callback", "https://claude.com/api/mcp/auth_callback"]);

const HEADERS = {
  "Content-Type": "text/html; charset=utf-8",
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Frame-Options": "DENY",
  "X-Content-Type-Options": "nosniff",
  // form-action fehlt absichtlich: Chrome würde sonst die Weiterleitung zurück zu Claude blockieren
  "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
};

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

function page(body: string, status = 200, extra?: Headers): Response {
  const headers = new Headers(extra);
  for (const [k, v] of Object.entries(HEADERS)) headers.set(k, v);
  return new Response(
    `<!doctype html><html lang="de"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Soul verbinden</title>
<style>
:root{color-scheme:light dark}
body{font:16px/1.5 -apple-system,system-ui,sans-serif;margin:0;min-height:100vh;display:grid;place-items:center;background:light-dark(#f4f4f2,#161616);color:light-dark(#1c1c1a,#eee)}
main{box-sizing:border-box;width:min(400px,calc(100% - 32px));margin:16px;padding:24px;border-radius:16px;background:light-dark(#fff,#222)}
h1{font-size:22px;margin:0 0 8px}p,ul{margin:0 0 16px}ul{padding-left:20px}
label{display:block;margin-bottom:12px;font-size:14px}
input{box-sizing:border-box;width:100%;margin-top:4px;padding:10px 12px;font:inherit;border:1px solid light-dark(#ccc,#444);border-radius:10px;background:transparent;color:inherit}
button{width:100%;padding:11px;font:inherit;font-weight:600;border:0;border-radius:10px;background:#0072d6;color:#fff;cursor:pointer}
button.no{margin-top:8px;background:transparent;color:inherit;font-weight:400}
.err{color:light-dark(#c62a2f,#ff8b8e)}small{display:block;margin-top:16px;opacity:.7}
</style><main>${body}</main></html>`,
    { status, headers },
  );
}

const loginPage = (handle: string, client: string, o: { error?: string; email?: string; headers?: Headers } = {}) =>
  page(
    `<h1>Soul mit Claude verbinden</h1>
<p>Die App von <strong>${esc(client)}</strong> darf danach:</p>
<ul><li>Aufgaben, Termine und Projekte lesen</li><li>neue anlegen</li></ul>
<p>Ändern und Löschen geht nicht. Journal, Mail und Finanzen bleiben außen vor.</p>
${o.error ? `<p class="err" role="alert">${esc(o.error)}</p>` : ""}
<form method="post">
<input type="hidden" name="handle" value="${esc(handle)}"><input type="hidden" name="client" value="${esc(client)}">
<label>E-Mail deines Soul-Kontos<input name="email" type="email" autocomplete="username" required value="${esc(o.email ?? "")}"></label>
<label>Passwort<input name="password" type="password" autocomplete="current-password" required></label>
<button name="decision" value="approve">Verbinden</button>
<button class="no" name="decision" value="deny" formnovalidate>Abbrechen</button>
</form><small>Das Passwort geht nur zur Anmeldung an Firebase und wird nicht gespeichert.</small>`,
    o.error ? 401 : 200,
    o.headers,
  );

const redirect = (to: string, headers: Headers) => {
  headers.set("Location", to);
  return new Response(null, { status: 302, headers });
};

const allowed = (r: AuthRequest) => ALLOWED_REDIRECTS.has(r.redirectUri);

export async function authorize(req: Request, env: Env): Promise<Response> {
  const oauth = env.OAUTH_PROVIDER;
  try {
    if (req.method === "GET") {
      const request = await oauth.parseAuthRequest(req);
      if (!allowed(request)) return page("<h1>Nicht erlaubt</h1><p>Diese App darf sich nicht mit Soul verbinden.</p>", 403);
      const details = await oauth.describeConsent(request);
      const consent = await oauth.beginConsent(request);
      return loginPage(consent.handle, details.clientDomain ?? details.redirectHost, { headers: consent.headers });
    }
    if (req.method !== "POST") return new Response(null, { status: 405, headers: { Allow: "GET, POST" } });

    const form = await req.formData();
    const field = (name: string) => String(form.get(name) ?? "");
    const handle = field("handle");
    if (field("decision") !== "approve") {
      const denied = await oauth.denyConsent(req, handle);
      return new Response(null, { status: 302, headers: denied.headers });
    }

    let user: Props;
    try {
      user = await signIn(env, field("email").trim(), field("password"));
    } catch (e) {
      // Der Vorgang ist noch nicht verbraucht: einfach nochmal versuchen lassen
      if (e instanceof SoulError) return loginPage(handle, field("client"), { error: e.message, email: field("email") });
      throw e;
    }
    const approved = await oauth.approveConsent(req, handle);
    if (!allowed(approved.request)) return page("<h1>Nicht erlaubt</h1>", 403);
    const { redirectTo } = await oauth.completeAuthorization({
      request: approved.request,
      userId: user.uid,
      metadata: {},
      scope: approved.request.scope,
      props: user,
    });
    return redirect(redirectTo, approved.headers);
  } catch (e) {
    if (e instanceof AuthorizationError && e.redirectTo && e.redirectUri && ALLOWED_REDIRECTS.has(e.redirectUri)) {
      return Response.redirect(e.redirectTo, 302);
    }
    if (e instanceof AuthorizationError || e instanceof CimdFetchError) {
      console.error("authorize", e.message);
      return page("<h1>Das hat nicht geklappt</h1><p>Die Anfrage ist abgelaufen oder ungültig. Starte die Verbindung in Claude neu.</p>", 400);
    }
    throw e;
  }
}
