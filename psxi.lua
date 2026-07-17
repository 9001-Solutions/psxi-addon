addon.name    = 'psxi';
addon.author  = 'Hanayaka';
addon.version = '1.1';
addon.desc    = 'Exports owned equipment and re-optimizes luashitacast gear sets against the current target.';
addon.link    = 'https://www.psxi.gg/';

require('common');
local socket = require('socket');
local json = require('json');

local capture = require('capture');
local client = require('client');
local config = require('config');
local files = require('files');
local store = require('store');

local function msg(text)
    print('\30\08[psxi] ' .. text);
end

local function export()
    local results = capture.inventory();
    local output = json.encode(results);
    if (ashita.misc.set_clipboard(output)) then
        msg(string.format('Copied %d equipment items to clipboard.', #results));
    else
        msg('Failed to copy to clipboard.');
    end
end

-- The server returns item ids; the profile equips by name. Names must come from
-- the client's own resource table or they will not match what it can equip.
local function resolveSets(raw)
    local out = {};
    if type(raw) ~= 'table' then return out; end
    for setName, gear in pairs(raw) do
        local resolved = {};
        local any = false;
        for slot, itemId in pairs(gear) do
            local name = capture.itemName(itemId);
            if name ~= nil and name ~= '' then
                resolved[slot] = name;
                any = true;
            end
        end
        if any then out[setName] = resolved; end
    end
    return out;
end

local function applyResponse(response, charName, playerId)
    local key = response.key;
    if type(key) ~= 'table' or key.zone == nil or key.name == nil then
        msg('Server response had no dispatch key; nothing written.');
        return;
    end

    local storePath = files.storePath(charName);

    local data = files.readStore(storePath) or store.new();
    -- A store written by an older addon may lack these; put() would then index nil.
    data.targets = data.targets or {};
    data.support = data.support or {};

    local sets = response.sets or {};
    store.put(data, key.zone, key.name, {
        damage = resolveSets(sets.damage),
        support = resolveSets(sets.support),
    });

    local ok, err = files.writeStore(storePath, data);
    if not ok then
        msg('Could not write store: ' .. tostring(err));
        return;
    end

    ok, err = files.write(files.companionPath(charName, playerId), store.emit(data));
    if not ok then
        msg('Could not write companion lua: ' .. tostring(err));
        return;
    end

    AshitaCore:GetChatManager():QueueCommand(-1, '/lac reload');
    msg(string.format('Optimized for %s. Reloading luashitacast.', tostring(key.name)));
end

local function luaOptimize()
    if not config.hasToken() then
        msg('Not logged in. Run /psxi login first.');
        return;
    end

    local target = capture.target();
    if target == nil then
        msg('No target. Target a mob and try again.');
        return;
    end

    -- Every live-memory read must happen here, on the game thread. The task
    -- below runs on another thread while the client keeps mutating that memory.
    local charName = capture.playerName();
    local playerId = capture.playerId();
    local payload = {
        character = capture.character(),
        inventory = capture.inventory(),
        target = target,
        buffs = capture.buffs(),
        addonVersion = addon.version,
    };
    payload.character.name = charName;

    msg(string.format('Optimizing for %s...', target.name));

    -- https.request blocks; running it here instead of on the game thread is
    -- what keeps the client from freezing for the whole timeout.
    ashita.tasks.once(0, function()
        local response, err = client.post(config.get(), '/optimize', payload);
        if response == nil then
            -- Deliberately leaves the store and companion untouched, so the
            -- previous companion and the baked sets keep working.
            -- Service error strings end in a period; strip it so the appended
            -- sentence does not render as "..site first.. Keeping current sets."
            msg('Optimize failed: ' .. (tostring(err):gsub('%.$', '')) .. '. Keeping current sets.');
            return;
        end
        applyResponse(response, charName, playerId);
    end);
end

local function login()
    local cfg = config.get();

    msg('Requesting device code...');
    ashita.tasks.once(0, function()
        local siteCfg = { endpoint = cfg.site, token = '', cafile = cfg.cafile, ssl_verify = cfg.ssl_verify };
        local device, err = client.post(siteCfg, '/auth/device', {});
        if device == nil or device.user_code == nil or device.device_code == nil then
            msg('Login failed: ' .. tostring(err or 'bad response'));
            return;
        end

        msg('Go to ' .. tostring(device.verify_url or (cfg.site .. '/link')));
        msg('and enter code: ' .. tostring(device.user_code));

        -- Poll until the user approves on the site. Bounded so a walked-away
        -- login cannot poll forever.
        local deadline = 300;
        local interval = tonumber(device.interval) or 5;
        local waited = 0;
        while waited < deadline do
            socket.sleep(interval);
            waited = waited + interval;

            local res = client.post(siteCfg, '/auth/token', { device_code = device.device_code });
            if res ~= nil and res.token ~= nil then
                config.setToken(res.token);
                msg('Logged in. Token saved to the addon config.');
                return;
            end
        end
        msg('Login timed out. Run /psxi login to try again.');
    end);
end

local HELP = {
    '/psxi export            - copy owned equipment to the clipboard',
    '/psxi login             - link this install to your psxi.gg account',
    '/psxi lua-optimize      - re-optimize gear for the current target',
    '/psxi endpoint <url>    - set the optimizer service url',
    '/psxi sslverify on|off  - toggle TLS certificate verification (default on)',
};

ashita.events.register('command', 'psxi_command_cb', function(e)
    local args = e.command:args();
    if (#args < 2 or args[1]:lower() ~= '/psxi') then
        return;
    end

    local sub = args[2]:lower();
    if (sub == 'export') then
        e.blocked = true;
        export();
    elseif (sub == 'login') then
        e.blocked = true;
        login();
    elseif (sub == 'lua-optimize') then
        e.blocked = true;
        luaOptimize();
    elseif (sub == 'endpoint') then
        e.blocked = true;
        if (#args < 3) then
            local current = config.get().endpoint;
            msg('Endpoint: ' .. (current ~= '' and current or '(unset)'));
        else
            config.setEndpoint(args[3]);
            msg('Endpoint set to ' .. args[3]);
        end
    elseif (sub == 'sslverify') then
        e.blocked = true;
        local arg = #args >= 3 and args[3]:lower() or '';
        if (arg == 'on' or arg == 'off') then
            config.setSslVerify(arg == 'on');
            if (arg == 'off') then
                msg('TLS verification OFF: the server is not authenticated. Only use this if a proxy or antivirus re-signs your HTTPS traffic.');
            else
                msg('TLS verification on.');
            end
        else
            msg('TLS verification: ' .. (config.get().ssl_verify ~= false and 'on' or 'off'));
        end
    elseif (sub == 'help') then
        e.blocked = true;
        for _, line in ipairs(HELP) do msg(line); end
    end
end);
