# Test fixtures

`profile_WAR.lua` is a snapshot of a profile emitted by the psxi generator
(`app/utils/lua-generator/buildout-codegen.ts` in the `psxi` repo). It is not
hand-written and should not be hand-edited.

It exists so `tests/e2e_test.lua` can run a real generated profile against a real
addon-written companion, which is the only place the two halves of the contract
meet: the set naming (`<Base>_<contentId>`), the dispatch key format
(`<zone>|<name>`, both lowercased), and the `{ sets = ..., dispatch = ... }`
shape the companion loader merges.

If the generator changes any of that, this fixture goes stale and the e2e test
fails. That failure is the point - it means the addon needs updating too.

To regenerate, call `generateProfileFromBuildout` from the psxi repo with a
damage buildout that bakes a `default` tier plus one `boss` tier entry, and write
the returned `lua` here. The e2e test expects the fixture to contain:

- a baked boss target `Korroloka Tunnel` / `King Arthro` -> content id `arthro`
- a baked default content id `def`
- sets `TP_arthro`, `WS_arthro`, `TP_def`, `WS_def`
