declare namespace Cloudflare {
  interface Env {
    DB?: D1Database;
    PICKUP_DEVICE?: string;
    PICKUP_VAULT?: string;
    PICKUP_LOCAL_NAME?: string;
    BUCKET?: R2Bucket;
  }
}
