// A separate scope keeps this subscription independent of the PWA cache worker.
window.pvPushSupported = () => window.isSecureContext && "serviceWorker" in navigator &&
  "Notification" in window && "PushManager" in window;
async function pvPushRegistration() {
  const reg = await navigator.serviceWorker.register("/fan-worker.js", {scope:"/alerts/"});
  if (reg.active) return reg;
  const worker = reg.installing || reg.waiting;
  if (!worker) throw Error("worker unavailable");
  await new Promise((resolve,reject) => {
    const timeout = setTimeout(() => reject(Error("timeout")), 10000);
    function ready() {
      if (worker.state !== "activated") return;
      clearTimeout(timeout);
      worker.removeEventListener("statechange",ready);
      resolve();
    }
    worker.addEventListener("statechange",ready);
    ready();
  });
  return reg;
}
window.pvPushSet = async (key) => {
  if (!window.pvPushSupported()) throw Error("unsupported");
  if (key && await Notification.requestPermission() !== "granted") throw Error("permission");
  const reg = await pvPushRegistration();
  const previous = await reg.pushManager.getSubscription();
  if (!key) {
    if (previous) await previous.unsubscribe();
    return "";
  }
  const bytes = Uint8Array.from(atob(key.replace(/-/g,"+").replace(/_/g,"/")),c=>c.charCodeAt(0));
  if (previous && new Uint8Array(previous.options.applicationServerKey).join() !== bytes.join()) await previous.unsubscribe();
  const sub=await reg.pushManager.subscribe({userVisibleOnly:true, applicationServerKey:bytes});
  return JSON.stringify(sub.toJSON());
};
