import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

/** Fait tourner pv-worker.js avec un faux navigateur : caches en mémoire et serveur simulé. */
function worker(version: string, stores: Map<string, Map<string, Response>>, server: (path: string) => Response | null) {
  const on: Record<string, (e: unknown) => void> = {}, asked: string[] = [];
  const caches = {
    keys: async () => [...stores.keys()],
    delete: async (n: string) => stores.delete(n),
    open: async (n: string) => {
      const m = stores.get(n) ?? new Map<string, Response>(); stores.set(n, m);
      return { keys: async () => [...m.keys()].map((url) => ({ url })), match: async (u: string) => m.get(u)?.clone(), put: async (u: string, r: Response) => void m.set(u, r) };
    },
  };
  const fetch = async (r: string | { url: string }) => {
    const url = typeof r === "string" ? r : r.url; asked.push(new URL(url).pathname);
    const a = server(new URL(url).pathname); if (!a) throw Error("hors ligne"); return a;
  };
  const self = { location: { origin: "https://app.test" }, addEventListener: (n: string, f: (e: unknown) => void) => { on[n] = f; }, skipWaiting: async () => {}, clients: { claim: async () => {} } };
  vm.runInNewContext(readFileSync(new URL("../apps/mobile/web/pv-worker.js", import.meta.url), "utf8").replaceAll("__VERSION__", version), { self, caches, fetch, URL, Response, Set });
  const run = async (n: string, e: object) => { const wait: Promise<unknown>[] = []; let answer: Promise<Response> | undefined; on[n]({ ...e, waitUntil: (p: Promise<unknown>) => wait.push(p), respondWith: (p: Promise<Response>) => { answer = p; } }); const r = await answer; await Promise.all(wait); return r; };
  const get = (path: string, mode = "no-cors", method = "GET") => run("fetch", { request: { url: "https://app.test" + path, mode, method, headers: new Headers() } });
  return { run, get, asked };
}
const file = (body: string, type = "text/javascript") => new Response(body, { headers: { "content-type": type } });

test("cache de l'app : hors ligne après la première visite, mise à jour complète, coupure sans dégât", async () => {
  const stores = new Map<string, Map<string, Response>>();
  const v = (n: number) => (p: string) => p === "/" ? file("accueil " + n, "text/html") : p === "/disparu.js" ? file("accueil " + n, "text/html") : file(p + " " + n);
  const one = worker("1", stores, v(1));
  await one.run("install", {}); await one.run("activate", {});
  await one.run("message", { data: ["https://app.test/main.dart.js?x=1", "https://app.test/disparu.js", "https://autre.test/a.js", "https://app.test/stades/q1.webp"] });
  assert.deepEqual([...stores.get("pv-1")!.keys()].sort(), ["https://app.test/", "https://app.test/main.dart.js"]);

  const offline = worker("1", stores, () => null);
  assert.equal(await (await offline.get("/?code=abc", "navigate"))!.text(), "accueil 1");
  assert.equal(await (await offline.get("/main.dart.js"))!.text(), "/main.dart.js 1");
  assert.equal(await offline.get("/stades/q1.webp"), undefined); // laissé au navigateur
  assert.equal(await offline.get("/", "no-cors", "POST"), undefined);

  // Coupure pendant une mise à jour : l'installation échoue, la version 1 reste entière.
  await assert.rejects(worker("2", stores, (p) => p === "/" ? v(2)(p) : null).run("install", {}));
  assert.equal(await (await offline.get("/main.dart.js"))!.text(), "/main.dart.js 1");

  const two = worker("3", stores, v(3));
  await two.run("install", {}); await two.run("activate", {});
  assert.deepEqual([...stores.keys()], ["pv-3"]);
  assert.equal(await (await two.get("/main.dart.js"))!.text(), "/main.dart.js 3");
  assert.equal(await (await two.get("/", "navigate"))!.text(), "accueil 3");
});
