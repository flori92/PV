self.addEventListener("push", event => {
  const data = event.data?.json();
  const slug = /^\d{4}-\d\d-\d\d-(matin|soir)$/.test(data?.slug) ? data.slug : null;
  if (!data || (!slug && !/^[a-f0-9-]{36}$/i.test(data.fixture))) return;
  event.waitUntil(self.registration.showNotification(data.title,{
    body:data.body, icon:"/icons/Icon-192.png", tag:"predvibe-"+data.id, data:{fixture:data.fixture,slug},
  }));
});
self.addEventListener("notificationclick", event => {
  event.notification.close();
  const {fixture:id,slug}=event.notification.data??{};
  if (!slug && !/^[a-f0-9-]{36}$/i.test(id)) return;
  const page=new URL(slug ? "/#/journal/"+slug : "/#/match/"+id+"?live=1",self.location.origin);
  event.waitUntil(self.clients.openWindow(page.href));
});
