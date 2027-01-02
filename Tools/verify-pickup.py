"""Check the exact personal Site template. Never ship a connected project."""
from pathlib import Path
import sys

contents = Path(sys.argv[1]) / "Contents"
template = contents / "Resources/OpenlistPickup"
source = Path(__file__).resolve().parent / "OpenlistPickup"
required = {
    "CONNECT.md", "connect.py", "site/app/layout.tsx", "site/app/globals.css",
    "site/app/page.tsx", "site/app/pickup-card.tsx", "site/app/mcp/route.ts",
    "site/app/pickup/[action]/route.ts", "site/lib/endpoint.ts", "site/lib/pickup.ts",
    "site/db/schema.ts", "site/cloudflare-env.d.ts", "site/checks/pickup.test.mjs",
    "site/public/openlist.png", "site/drizzle/meta/_journal.json",
    "site/drizzle/0000_outgoing_leo.sql", "site/drizzle/meta/0000_snapshot.json",
    "site/drizzle/0001_jazzy_brother_voodoo.sql", "site/drizzle/meta/0001_snapshot.json",
}


def invalid(reason):
    raise SystemExit("Invalid release bundle: " + reason)


if any((contents / path).exists() for path in (
    "Helpers/openlist-dot", "Helpers/tunnel-client-runtime", "Resources/OpenAITunnel"
)):
    invalid("stale tunnel files. Clean the app output and rebuild.")
if template.is_symlink() or any(path.is_symlink() for path in template.rglob("*")):
    invalid("unexpected link in OpenlistPickup")
if {p.relative_to(template).as_posix() for p in template.rglob("*") if p.is_file()} != required:
    invalid("unexpected or missing OpenlistPickup files")
for name in required:
    if (template / name).read_bytes() != (source / name).read_bytes():
        invalid("stale OpenlistPickup files")
