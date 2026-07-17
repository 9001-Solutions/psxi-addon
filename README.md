# psxi

An [Ashita v4](https://ashitaxi.com/) addon for Final Fantasy XI. It exports the
equipment you own, and re-optimizes your luashitacast gear sets against whatever
you are currently targeting.

## Installation

Copy the addon files into your Ashita `addons/psxi/` directory:

```
addons/
  psxi/
    psxi.lua
    capture.lua
    client.lua
    config.lua
    files.lua
    slips.lua
    store.lua
```

Load it in-game with `/addon load psxi`.

## Commands

| Command | Description |
|---------|-------------|
| `/psxi export` | Copy a deduplicated JSON list of owned equipment to the clipboard |
| `/psxi login` | Link this install to your psxi.gg account (device-code flow) |
| `/psxi lua-optimize` | Re-optimize gear for the current target and reload luashitacast |
| `/psxi endpoint <url>` | Set the optimizer service url |
| `/psxi sslverify on\|off` | Toggle TLS certificate verification (default on) |
| `/psxi help` | List commands |

## Export output

```json
[
  {"id": 16396, "name": "Excalibur", "count": 1},
  {"id": 15001, "name": "Rajas Ring", "count": 2}
]
```

| Field | Type | Description |
|-------|------|-------------|
| `id` | number | The item's resource ID |
| `name` | string | The item's English name |
| `count` | number | Total copies owned across all containers and slips |

Containers scanned: Inventory, Safe, Safe 2, Storage, Temporary, Locker, Satchel,
Sack, Case, Wardrobe 1-8, and all Storage Slips.

## How lua-optimize works

1. You target a mob and run `/psxi lua-optimize`.
2. The addon reads your job, inventory, buffs, and the target, and POSTs them to
   the optimizer service with your bearer token.
3. The service returns optimized sets for that target.
4. The addon updates its JSON store, regenerates
   `<char>_psxi_dynamic.lua` into your luashitacast profile directory, and runs
   `/lac reload`.
5. The generated psxi profile loads that companion file and merges its sets and
   dispatch keys over the baked ones.

The addon never optimizes anything itself; it moves data and rewrites the
companion file. Your generated profile works fully standalone without this addon
- the runtime path only adds coverage for targets that were not baked at
generation time, and refreshes sets after your inventory changes.

On failure or timeout nothing is written, so the previous companion and the baked
sets keep working.

## Service contract

The optimizer service must implement this. `<endpoint>` is set via
`/psxi endpoint <url>`; auth routes are on the site (`https://www.psxi.gg`).

### `POST <endpoint>/optimize`

Headers: `Authorization: Bearer <token>`, `Content-Type: application/json`.

```json
{
  "character": {
    "name": "Tester",
    "job": 1, "subjob": 2,
    "jobLevel": 75, "subjobLevel": 37
  },
  "inventory": [{"id": 16396, "name": "Excalibur", "count": 1}],
  "target": {"zone": "Korroloka Tunnel", "name": "King Arthro", "id": 17346801},
  "buffs": [43, 33],
  "addonVersion": "1.1"
}
```

The addon deliberately does NOT send `serverKey`, `presetId`, or `merits`. The
service resolves those from the character profile linked to the token:

- Ashita exposes no per-category merit API. `IPlayer` has only `GetMeritPoints()`
  and `GetMeritPointsMax()` - the unspent count, not the allocation - so merits
  cannot be captured from the game and must come from the site profile.
- `serverKey` and `presetId` are site-side settings the addon has no view of.

Response:

```json
{
  "key": {"zone": "Korroloka Tunnel", "name": "King Arthro"},
  "sets": {
    "damage":  {"TP": {"Head": 12345}, "WS": {"Head": 12346}},
    "support": {"Precast": {"Head": 12347}}
  }
}
```

- `sets` are keyed by **set base name** (`TP`, `WS`, `Midshot`, `Nuke`, `MB` for
  damage; `Precast`, `Idle`, `Cure`, ... for support), not by internal phase id.
  The base names are the generator's, so the service should derive them from
  `set-scheme.ts` rather than hardcoding a second mapping here.
- Slot keys are **luashitacast slot names** (`Main`, `Head`, `Ring1`, ...), so
  the addon does not carry a duplicate copy of the generator's slot map.
- Slot values are **item ids**. The addon resolves them to names through the
  client's own resource table, because the profile equips by name and the name
  must match the client's language.
- `key` is echoed back rather than taken from the request, so the service can
  resolve the live target to whatever mob it actually optimized against.

### `POST <site>/auth/device` and `POST <site>/auth/token`

`/psxi login` posts an empty body to `/auth/device` and expects
`{ device_code, user_code, verify_url, interval }`. It then polls `/auth/token`
with `{ device_code }` until the response carries `{ token }`, for up to 5
minutes.

## Configuration

Settings live in `config/addons/psxi/settings.lua`.

| Key | Description |
|-----|-------------|
| `endpoint` | Optimizer service base url. Unset by default. |
| `site` | Site running the auth flow. Defaults to `https://www.psxi.gg`. |
| `token` | Bearer token, written by `/psxi login`. |
| `cafile` | Absolute path to a PEM CA bundle. Unset means the bundled `cacert.pem`. |
| `ssl_verify` | TLS certificate verification. Defaults to `true`. See below. |

Your token lives here and never in the generated luashitacast profile, so sharing
your lua does not leak it.

### TLS verification

The addon ships `cacert.pem` (the Mozilla root CA bundle, via the curl project)
and verifies the server certificate against it by default. There is nothing to
install or configure; the file rides along in the addon folder.

If your HTTPS traffic is re-signed by an antivirus or corporate proxy,
verification will fail against those replacement certificates. Either point
`cafile` at a bundle containing your proxy's root, or as a last resort run
`/psxi sslverify off`. With verification off the server is **not
authenticated**: an attacker on your network could capture your bearer token
and forge optimizer responses.

The bundle contains only long-lived root certificates, so it does not need
routine updates; it is refreshed opportunistically with addon releases from
[curl.se/ca](https://curl.se/docs/caextract.html).

The token is scoped to reading gear and requesting optimizations, and is
revocable from the site.

## Development

Tests run under LuaJIT, which matches Ashita's Lua runtime:

```
luajit tests/store_test.lua
luajit tests/client_test.lua
luajit tests/e2e_test.lua
```

`store.lua` is deliberately free of Ashita globals, json, and io so it can be
tested directly. `tests/e2e_test.lua` runs a real generated profile against a
real addon-written companion with the Ashita surface stubbed - see
`tests/fixtures/README.md`.

## Requirements

- Ashita v4
- The psxi profile generator at https://www.psxi.gg (for `/psxi lua-optimize`)
