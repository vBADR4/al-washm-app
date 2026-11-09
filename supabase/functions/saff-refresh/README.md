# Hosted SAFF refresh

`index.ts` fetches the official current-season league schedule and group table.
It accepts POST with the project's public `apikey`; it never accepts match data
or source URLs from the caller. `verify_jwt` must be false because this handler
validates API keys itself, including modern publishable keys. The anonymous key
does not authorize direct writes: database writes use server environment keys
and the service-role-only `claim_saff_refresh` and `apply_saff_refresh` RPCs.

`claim_saff_refresh()` serializes source imports for 15 minutes. The atomic
`apply_saff_refresh(payload)` must retain archive seasons and skip rows carrying
`details.editor_modified=true`. Its payload is:

```json
{
  "competition_id": "417",
  "season": "2026–2027",
  "verified_at": "2026-11-08T12:00:00Z",
  "records": []
}
```

The parser requires 30 distinct team-24 fixtures and the complete 16-team group
before returning records. A source layout change, missing page, invalid encoding
or incomplete result therefore leaves the existing database snapshot intact.
Before creating any DOM, it reduces the 1.6 MB championship page to approximately
64 KB of team-24 fixture rows, their date anchors, and the correct group table.
Season discovery separately reads only selectors and the competition heading.
This bounds DOM allocation and reduces CPU work in the hosted Edge worker.
Same-day scores require explicit completion evidence. Published administrative
points notes remain separate from points. No external runtime packages are used.

Run parser checks with:

```powershell
node --test supabase/functions/saff-refresh/parser_test.mjs
```

The synthetic tests always run. If the gitignored official HTML cache exists,
the integration test compares all 31 current records against Python's imported
snapshot. Cache files are normalized UTF-8; network decoding separately honors
SAFF's HTTP Windows-1256 declaration over its misleading HTML meta tag.
