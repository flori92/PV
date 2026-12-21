self.addEventListener("push", event => {
  const data = event.data?.json();
  if (!data || !/^[a-f0-9-]{36}$/i.test(data.fixture)) return;
  event.waitUntil(self.registration.showNotification(data.title,{
    body:data.body, icon:"/icons/Icon-192.png", tag:"predvibe-"+data.id, data:{fixture:data.fixture},
  }));
});
self.addEventListener("notificationclick", event => {
  event.notification.close();
  const id=event.notification.data?.fixture;
  if (!/^[a-f0-9-]{36}$/i.test(id)) return;
  const page=new URL("/#/match/"+id+"?live=1",self.location.origin);
  event.waitUntil(self.clients.openWindow(page.href));
});
