// Simulation, jamais d'achat. Utiliser les devis réels avant l'activation.
const amount = (key, fallback) => {
  const x = Number(process.env[key] ?? fallback);
  if (!Number.isFinite(x) || x < 0 || (key === "EUR_PER_USD" && !x)) throw Error(key);
  return x;
};
const lines = {
  football: amount("FOOTBALL_USD", 16), basketball: amount("BASKET_USD", 13),
  multisport: amount("SPORTSDB_USD", 20), tennis: amount("TENNIS_USD", 9.99),
  searchAndGeneration: amount("NEWS_USD", 0), infrastructure: amount("SUPABASE_USD", 10),
};
const dollars = Object.values(lines).reduce((a,b) => a+b, 0);
const total = dollars * amount("EUR_PER_USD", 1) * (1 + amount("TAX_PERCENT",20)/100) + amount("EXTRA_EUR",0);
console.log({ lines, dollars: dollars.toFixed(2), totalEUR: total.toFixed(2), marginEUR: (100-total).toFixed(2) });
if (total>100) {
  console.error("Enveloppe dépassée. Recalculer avant activation.");
  process.exitCode = 1;
}
