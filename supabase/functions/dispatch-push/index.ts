import webpush from "npm:web-push@3.6.7";

type PushSubscription = {
  endpoint: string;
  expirationTime: number | null;
  keys: { p256dh: string; auth: string };
};

type PushRequest = {
  title: string;
  message: string;
  url: string;
  subscriptions: PushSubscription[];
};

const json = (body: object, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" }
  });

Deno.serve(async request => {
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const expectedSecret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  const publicKey = Deno.env.get("VAPID_PUBLIC_KEY");
  const privateKey = Deno.env.get("VAPID_PRIVATE_KEY");
  const subject = Deno.env.get("VAPID_SUBJECT");

  if (!expectedSecret || !publicKey || !privateKey || !subject) {
    console.error("Push environment is incomplete.");
    return json({ error: "Push is not configured." }, 503);
  }

  if (request.headers.get("x-aquamanager-webhook-secret") !== expectedSecret) {
    return json({ error: "Unauthorized" }, 401);
  }

  let payload: PushRequest;
  try {
    payload = await request.json();
  } catch {
    return json({ error: "Invalid JSON body." }, 400);
  }

  if (
    typeof payload.title !== "string" ||
    payload.title.length > 120 ||
    typeof payload.message !== "string" ||
    payload.message.length > 1000 ||
    typeof payload.url !== "string" ||
    !payload.url.startsWith("/") ||
    payload.url.startsWith("//") ||
    !Array.isArray(payload.subscriptions) ||
    payload.subscriptions.length > 20 ||
    payload.subscriptions.some(subscription => {
      try {
        const endpoint = new URL(subscription.endpoint);
        return endpoint.protocol !== "https:" ||
          Boolean(endpoint.username || endpoint.password) ||
          typeof subscription.keys?.p256dh !== "string" ||
          typeof subscription.keys?.auth !== "string";
      } catch {
        return true;
      }
    })
  ) {
    return json({ error: "Invalid push payload." }, 400);
  }

  webpush.setVapidDetails(subject, publicKey, privateKey);

  const results = await Promise.allSettled(
    payload.subscriptions.map(subscription =>
      webpush.sendNotification(
        subscription,
        JSON.stringify({
          title: payload.title,
          body: payload.message,
          url: payload.url
        })
      )
    )
  );
  const failed = results.filter(result => result.status === "rejected");

  if (failed.length) {
    console.error(`Push delivery failed for ${failed.length} subscription(s).`);
    return json({ sent: results.length - failed.length, failed: failed.length }, 502);
  }

  return json({ sent: results.length, failed: 0 });
});
