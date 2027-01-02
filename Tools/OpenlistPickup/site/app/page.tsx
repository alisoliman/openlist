import { env } from "cloudflare:workers";
import { requireChatGPTUser } from "./chatgpt-auth";
import { connected } from "@/lib/pickup";
import { Pickup } from "./pickup-card";

export const dynamic = "force-dynamic";
export default async function Page() {
  const owner = await requireChatGPTUser("/");
  const active = !!env.DB && await connected(env.DB, owner.userId);
  const name = env.PICKUP_LOCAL_NAME === "openlist-handoffs-dev" ? "openlist-handoffs-dev" : "openlist-handoffs";
  return <Pickup active={active} name={name} />;
}
