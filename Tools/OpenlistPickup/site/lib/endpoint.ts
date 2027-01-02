import { env } from "cloudflare:workers";
import { database, handle } from "./pickup";

export async function serve(request: Request) {
  if (!env.DB || !env.PICKUP_VAULT || !env.PICKUP_DEVICE) return Response.json({ error: "Not configured" }, { status: 503 });
  return handle(request, { store: database(env.DB), device: env.PICKUP_DEVICE, vault: env.PICKUP_VAULT });
}
