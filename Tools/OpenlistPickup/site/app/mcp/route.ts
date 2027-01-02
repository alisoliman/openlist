import { serve } from "@/lib/endpoint";
export async function POST(request: Request) { return serve(request); }
