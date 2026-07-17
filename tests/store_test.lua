-- Run: luajit tests/store_test.lua   (LuaJIT matches Ashita's runtime)
package.path = './?.lua;../?.lua;' .. package.path;

local store = require('store');
local harness = require('tests.harness');
local check, eq = harness.check, harness.eq;

-- Loads emitted source the way gFunc.LoadFile does (loadfile + call), so these
-- assert real returned tables rather than matching strings.
local function loadEmitted(src)
    local fn, err = loadstring(src);
    if not fn then error('emitted lua failed to parse: ' .. tostring(err), 2); end
    return fn();
end

check('dispatchKey lowercases and trims to match the profile lookup', function()
    -- profile does dispatchByKey[zone .. '|' .. string.lower(name)] with a
    -- lowercased zone, so both halves must be normalized the same way.
    eq(store.dispatchKey('Korroloka Tunnel', 'King Arthro'), 'korroloka tunnel|king arthro');
    eq(store.dispatchKey('  Korroloka Tunnel  ', ' King Arthro '), 'korroloka tunnel|king arthro');
end);

check('contentId is a lua-safe token prefixed so it cannot collide with baked ids', function()
    eq(store.contentId('Korroloka Tunnel', 'King Arthro'), 'dyn_korroloka_tunnel_king_arthro');
    eq(store.contentId("Ru'Lude Gardens", 'Ix Alu'), 'dyn_ru_lude_gardens_ix_alu');
    -- runs of junk collapse and never leave a trailing underscore
    eq(store.contentId('Zone -- X', '!!'), 'dyn_zone_x');
end);

check('put accumulates one entry per target and re-put is idempotent', function()
    local data = store.new();
    store.put(data, 'Zone A', 'Mob A', { damage = { TP = { Head = 'a' } } });
    store.put(data, 'Zone B', 'Mob B', { damage = { TP = { Head = 'b' } } });
    eq(store.count(data), 2, 'two distinct targets');

    store.put(data, 'Zone A', 'Mob A', { damage = { TP = { Head = 'a2' } } });
    eq(store.count(data), 2, 'same target overwrites rather than appends');
    eq(data.targets['zone a|mob a'].damage.TP.Head, 'a2');
end);

check('support sets live once at top level, refreshed by the latest call', function()
    local data = store.new();
    store.put(data, 'Zone A', 'Mob A', { support = { Precast = { Head = 'old' } } });
    store.put(data, 'Zone B', 'Mob B', { support = { Precast = { Head = 'new' } } });
    -- support is content-independent; storing per-target would let sort order pick a stale one
    eq(data.support.Precast.Head, 'new');
    eq(store.count(data), 2);
end);

check('emit returns a table of sets and dispatch that loads cleanly', function()
    local data = store.new();
    store.put(data, 'Korroloka Tunnel', 'King Arthro', {
        damage = { TP = { Head = 'Optical Hat' }, WS = { Head = 'Hecatomb Cap' } },
        support = { Precast = { Head = 'Walahra Turban' } },
    });
    local out = loadEmitted(store.emit(data));

    eq(out.sets.TP_dyn_korroloka_tunnel_king_arthro.Head, 'Optical Hat');
    eq(out.sets.WS_dyn_korroloka_tunnel_king_arthro.Head, 'Hecatomb Cap');
    -- support keeps its plain name so it merges over the baked support set
    eq(out.sets.Precast.Head, 'Walahra Turban');
    eq(out.dispatch['korroloka tunnel|king arthro'], 'dyn_korroloka_tunnel_king_arthro');
end);

check('emit escapes quotes in item names', function()
    local data = store.new();
    store.put(data, 'Z', 'M', { damage = { TP = { Neck = "Peacock Amulet's Twin" } } });
    local out = loadEmitted(store.emit(data));
    eq(out.sets.TP_dyn_z_m.Neck, "Peacock Amulet's Twin");
end);

check('emit of an empty store still loads and yields empty tables', function()
    local out = loadEmitted(store.emit(store.new()));
    eq(type(out.sets), 'table');
    eq(type(out.dispatch), 'table');
    eq(next(out.sets), nil);
end);

check('emit is byte-stable across regeneration so the file does not churn', function()
    local function build()
        local d = store.new();
        -- inserted in an order that differs from sorted order
        store.put(d, 'Zone Z', 'Mob Z', { damage = { TP = { Head = 'z' } } });
        store.put(d, 'Zone A', 'Mob A', { damage = { TP = { Head = 'a' }, WS = { Head = 'b' } } });
        store.put(d, 'Zone A', 'Mob A', { support = { Idle = { Head = 'i' }, Precast = { Head = 'p' } } });
        return store.emit(d);
    end
    eq(build(), build(), 'same store must emit identical bytes');
end);

check('emit orders slots canonically, not by table iteration', function()
    local data = store.new();
    store.put(data, 'Z', 'M', {
        damage = { TP = { Feet = 'f', Head = 'h', Main = 'm', Body = 'b' } },
    });
    local src = store.emit(data);
    local iMain = src:find('Main', 1, true);
    local iHead = src:find('Head', 1, true);
    local iBody = src:find('Body', 1, true);
    local iFeet = src:find('Feet', 1, true);
    assert(iMain < iHead and iHead < iBody and iBody < iFeet,
        'slots must follow FFXI equip order (Main, Head, Body, Feet)');
end);

check('emit drops a set with no slots rather than emitting an empty table', function()
    local data = store.new();
    store.put(data, 'Z', 'M', { damage = { TP = {}, WS = { Head = 'h' } } });
    local out = loadEmitted(store.emit(data));
    eq(out.sets.TP_dyn_z_m, nil);
    eq(out.sets.WS_dyn_z_m.Head, 'h');
end);

harness.finish();
