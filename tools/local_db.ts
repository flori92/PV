// Ces deux outils simulent des identités et ne doivent jamais accepter une base distante.
export function localDatabase(url: string | undefined, name: "pv_dev" | "pv_test") {
  const raw = url ?? "postgres://postgres@127.0.0.1:55432/" + name;
  // Aucun paramètre de requête pouvant redéfinir host ou database dans node-postgres.
  if (!/^postgres(?:ql)?:\/\/(?:[A-Za-z0-9_.%~-]+(?::[A-Za-z0-9_.%~-]+)?@)?(?:127\.0\.0\.1|localhost)(?::[0-9]{1,5})?\/pv_(?:test|dev)$/.test(raw)
      || !raw.endsWith("/" + name)) {
    throw new Error("Base locale requise sur 127.0.0.1, nom attendu " + name);
  }
  const parsed = new URL(raw);
  parsed.hostname = "127.0.0.1";
  return parsed.href;
}
