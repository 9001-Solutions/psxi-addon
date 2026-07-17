-- Reads live game state via core Ashita. This is addon-only work: the generated
-- luashitacast profile is held to the documented gData/gFunc surface and must
-- never do any of this.

require('common');
local slips = require('slips');

local capture = {};

local STORAGES = {
    { id = 0,  name = 'Inventory' },
    { id = 1,  name = 'Safe' },
    { id = 2,  name = 'Storage' },
    { id = 3,  name = 'Temporary' },
    { id = 4,  name = 'Locker' },
    { id = 5,  name = 'Satchel' },
    { id = 6,  name = 'Sack' },
    { id = 7,  name = 'Case' },
    { id = 8,  name = 'Wardrobe' },
    { id = 9,  name = 'Safe 2' },
    { id = 10, name = 'Wardrobe 2' },
    { id = 11, name = 'Wardrobe 3' },
    { id = 12, name = 'Wardrobe 4' },
    { id = 13, name = 'Wardrobe 5' },
    { id = 14, name = 'Wardrobe 6' },
    { id = 15, name = 'Wardrobe 7' },
    { id = 16, name = 'Wardrobe 8' },
};

local function bit(p)
    return 2 ^ (p - 1);
end

local function hasBit(x, p)
    return x % (p + p) >= p;
end

local function memory()
    return AshitaCore:GetMemoryManager();
end

local function resources()
    return AshitaCore:GetResourceManager();
end

-- GetString returns a null-padded buffer; the trailing \x00 must go or every
-- string compare and dispatch-key match silently fails.
local function trimNulls(s)
    if type(s) ~= 'string' then return nil; end
    return (s:gsub('%z+$', ''));
end

function capture.itemName(id)
    local res = resources():GetItemById(id);
    if res == nil or res.Name == nil then return nil; end
    return trimNulls(res.Name[1]);
end

function capture.inventory()
    local inventory = memory():GetInventory();
    local seen = {};
    local results = {};
    local storageSlips = {};

    -- Slots == 0 means the item is not equippable; the generator only ever
    -- optimizes gear, so anything else is noise in the payload.
    local function collect(id, res)
        if res == nil or res.Slots == nil or res.Slots == 0 then return; end
        if seen[id] then
            results[seen[id]].count = results[seen[id]].count + 1;
            return;
        end
        results[#results + 1] = { id = id, name = trimNulls(res.Name[1]), count = 1 };
        seen[id] = #results;
    end

    for _, v in ipairs(STORAGES) do
        for j = 0, inventory:GetContainerCountMax(v.id), 1 do
            local itemEntry = inventory:GetContainerItem(v.id, j);
            if (itemEntry.Id ~= 0 and itemEntry.Id ~= 65535) then
                local res = resources():GetItemById(itemEntry.Id);
                if (res ~= nil) then
                    collect(itemEntry.Id, res);
                    if (slips.items[itemEntry.Id] ~= nil) then
                        storageSlips[#storageSlips + 1] = itemEntry;
                    end
                end
            end
        end
    end

    for _, slip in ipairs(storageSlips) do
        local slipItems = slips.items[slip.Id];
        local extra = slip.Extra;

        for i, slipItemId in ipairs(slipItems) do
            if (slipItemId ~= 0) then
                local byte = struct.unpack('B', extra, math.floor((i - 1) / 8) + 1);
                if (byte < 0) then byte = byte + 256; end

                if (hasBit(byte, bit((i - 1) % 8 + 1))) then
                    collect(slipItemId, resources():GetItemById(slipItemId));
                end
            end
        end
    end

    return results;
end

function capture.playerName()
    return trimNulls(memory():GetParty():GetMemberName(0));
end

function capture.playerId()
    return memory():GetParty():GetMemberServerId(0);
end

-- Must match the profile's currentZone(), which reads
-- gData.GetEnvironment().Area - LuAshitacast builds that from this same
-- zones.names lookup. Any divergence and the dispatch key never matches.
-- Known gap: LuAshitacast also runs ShiftJIS->UTF8. That is identity for the
-- ASCII English zone table, but on a JP client the keys will differ and the
-- runtime path degrades to the baked sets.
function capture.zoneName()
    local id = memory():GetParty():GetMemberZone(0);
    return trimNulls(resources():GetString('zones.names', id));
end

function capture.character()
    local player = memory():GetPlayer();
    return {
        job = player:GetMainJob(),
        subjob = player:GetSubJob(),
        jobLevel = player:GetMainJobLevel(),
        subjobLevel = player:GetSubJobLevel(),
    };
end

function capture.buffs()
    local out = {};
    local buffs = memory():GetPlayer():GetBuffs();
    if buffs == nil then return out; end
    for _, id in ipairs(buffs) do
        -- 255 is the empty-slot filler in the buff array.
        if id ~= nil and id ~= 255 and id ~= -1 then
            out[#out + 1] = id;
        end
    end
    return out;
end

function capture.target()
    local target = memory():GetTarget();
    if target == nil then return nil; end

    local index = target:GetTargetIndex(0);
    if index == nil or index == 0 then return nil; end

    local name = trimNulls(memory():GetEntity():GetName(index));
    if name == nil or name == '' then return nil; end

    return {
        zone = capture.zoneName(),
        name = name,
        id = memory():GetEntity():GetServerId(index),
    };
end

return capture;
