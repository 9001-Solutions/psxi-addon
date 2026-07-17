-- End-to-end: a REAL codegen-generated profile loading a REAL addon-written
-- companion, with the Ashita surface stubbed. Proves the runtime path actually
-- reaches an un-baked target.
--
-- Run: luajit tests/e2e_test.lua
--
-- The fixture is a snapshot of psxi's generated output (buildout-codegen.ts).
-- It pins the profile/companion contract: if the generator changes how it loads
-- or dispatches the companion, this SHOULD fail - regenerate the fixture and
-- fix the addon to match. See tests/fixtures/README.md.
package.path = './?.lua;../?.lua;' .. package.path;

local store = require('store');
local harness = require('tests.harness');
local check, eq = harness.check, harness.eq;

local PROFILE = arg[1] or 'tests/fixtures/profile_WAR.lua';

-- Builds the companion the addon would write for an un-baked target.
local function companionFor(zone, name)
    local d = store.new();
    store.put(d, zone, name, {
        damage = { TP = { Head = 'DYN TP Head' }, WS = { Head = 'DYN WS Head' } },
        support = { Precast = { Head = 'DYN Precast Head' } },
    });
    return store.emit(d);
end

-- Loads the generated profile with a stubbed Ashita/luashitacast surface.
-- companionSrc = nil simulates a player with no addon installed.
local function loadProfile(companionSrc, zone, targetName)
    local equipped = {};
    local chatLines = {};

    _G.AshitaCore = {
        GetInstallPath = function() return 'C:\\ashita\\'; end,
    };
    _G.gState = { PlayerName = 'Tester', PlayerId = 123 };
    _G.ashita = {
        fs = {
            exists = function(p)
                if companionSrc == nil then return false; end
                -- assert the profile looks in the dir LoadFile actually searches
                eq(p, 'C:\\ashita\\config\\addons\\luashitacast\\Tester_123\\Tester_psxi_dynamic.lua',
                    'companion path');
                return true;
            end,
        },
    };
    _G.gFunc = {
        LoadFile = function(name)
            chatLines[#chatLines + 1] = 'LoadFile:' .. name;
            if companionSrc == nil then return nil; end
            return assert(loadstring(companionSrc))();
        end,
        EquipSet = function(set) equipped[#equipped + 1] = set; end,
    };
    _G.gData = {
        GetPlayer = function() return { Name = 'Tester', Status = 'Engaged', HP = 1000, HPP = 100 }; end,
        GetEnvironment = function() return { Area = zone }; end,
        GetActionTarget = function() return { Name = targetName }; end,
        GetTargetIndex = function() return nil; end,
        GetEntity = function() return nil; end,
        GetBuffCount = function() return 0; end,
        GetAction = function() return nil; end,
    };

    local profile = assert(loadfile(PROFILE))();
    return profile, equipped, chatLines;
end

check('BASELINE: baked target resolves to its baked set without any addon', function()
    local p, equipped = loadProfile(nil, 'Korroloka Tunnel', 'King Arthro');
    p.HandleWeaponskill();
    eq(#equipped, 1);
    eq(equipped[1].Head, 'WS Arthro Head');
end);

check('BASELINE: un-baked target falls back to the Default set without an addon', function()
    local p, equipped = loadProfile(nil, 'Dynamis-Bastok', 'Vanguard Eye');
    p.HandleWeaponskill();
    eq(equipped[1].Head, 'WS Def Head', 'no companion -> baked default');
end);

check('no-addon load never calls LoadFile, so no chat error is printed', function()
    local _, _, chatLines = loadProfile(nil, 'Korroloka Tunnel', 'King Arthro');
    -- gFunc.LoadFile prints "File not found matching:" when the file is absent;
    -- the exists guard is the only thing preventing that for every no-addon user.
    eq(#chatLines, 0, 'LoadFile must not be called when the companion is absent');
end);

check('THE POINT: an un-baked target resolves to the companion set', function()
    local src = companionFor('Dynamis-Bastok', 'Vanguard Eye');
    local p, equipped = loadProfile(src, 'Dynamis-Bastok', 'Vanguard Eye');
    p.HandleWeaponskill();
    eq(equipped[1].Head, 'DYN WS Head', 'companion dispatch entry must be reachable');
end);

check('companion TP set drives HandleDefault while engaged', function()
    local src = companionFor('Dynamis-Bastok', 'Vanguard Eye');
    local p, equipped = loadProfile(src, 'Dynamis-Bastok', 'Vanguard Eye');
    p.HandleDefault();
    eq(equipped[#equipped].Head, 'DYN TP Head');
end);

check('companion overrides a BAKED target too (companion first, then baked)', function()
    local src = companionFor('Korroloka Tunnel', 'King Arthro');
    local p, equipped = loadProfile(src, 'Korroloka Tunnel', 'King Arthro');
    p.HandleWeaponskill();
    eq(equipped[1].Head, 'DYN WS Head', 'fresh runtime set must win over the baked one');
end);

check('a companion for one target does not leak into another', function()
    local src = companionFor('Dynamis-Bastok', 'Vanguard Eye');
    -- the Dynamis case from asset 10: a set optimized on one mob must not fire for another
    local p, equipped = loadProfile(src, 'Korroloka Tunnel', 'King Arthro');
    p.HandleWeaponskill();
    eq(equipped[1].Head, 'WS Arthro Head', 'unrelated target must keep its baked set');
end);

check('companion support set merges over baked support', function()
    local src = companionFor('Dynamis-Bastok', 'Vanguard Eye');
    local p = loadProfile(src, 'Dynamis-Bastok', 'Vanguard Eye');
    eq(p.Sets.Precast.Head, 'DYN Precast Head');
end);

harness.finish();
