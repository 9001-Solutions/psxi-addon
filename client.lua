-- HTTPS transport. LuaSec's https.request is a blocking C call: callers MUST
-- run it off the game thread (ashita.tasks.once) or the client freezes for the
-- whole timeout.

local https = require('socket.ssl.https');
local ltn12 = require('socket.ltn12');
local json = require('json');

local client = {};

-- Bounds the worst-case stall. LuaSec defaults to 60s, which would be a minute
-- of frozen client at a raid.
local TIMEOUT = 3;

local function decodeBody(resp)
    local decoded;
    pcall(function()
        decoded = json.decode(table.concat(resp));
    end);
    return decoded;
end

-- `addon` is Ashita's global; absent under the test harness, where the nil
-- cafile makes a real handshake fail closed rather than skip verification.
local function bundledCafile()
    if addon ~= nil and addon.path ~= nil then
        return addon.path .. 'cacert.pem';
    end
    return nil;
end

local function tlsParams(cfg)
    if cfg.ssl_verify == false then
        return 'none', nil;
    end
    local cafile = cfg.cafile;
    if cafile == nil or cafile == '' then
        cafile = bundledCafile();
    end
    return 'peer', cafile;
end

function client.post(cfg, path, payload)
    if cfg.endpoint == nil or cfg.endpoint == '' then
        return nil, 'no endpoint configured (/psxi endpoint <url>)';
    end

    local body = json.encode(payload);
    local resp = {};
    local verify, cafile = tlsParams(cfg);

    local headers = {
        ['Content-Type'] = 'application/json',
        ['Content-Length'] = tostring(#body),
    };
    if cfg.token ~= nil and cfg.token ~= '' then
        headers['Authorization'] = 'Bearer ' .. cfg.token;
    end

    https.TIMEOUT = TIMEOUT;

    local ok, code = https.request({
        url = cfg.endpoint .. path,
        method = 'POST',
        headers = headers,
        source = ltn12.source.string(body),
        sink = ltn12.sink.table(resp),
        protocol = 'any',
        options = { 'all', 'no_sslv2', 'no_sslv3', 'no_tlsv1' },
        verify = verify,
        cafile = cafile,
    });

    if not ok then
        return nil, tostring(code);
    end
    local decoded = decodeBody(resp);

    if code ~= 200 then
        if type(decoded) == 'table' and type(decoded.error) == 'string' and decoded.error ~= '' then
            return nil, decoded.error;
        end
        return nil, 'server returned ' .. tostring(code);
    end

    if decoded == nil then
        return nil, 'could not decode response';
    end

    return decoded, nil;
end

return client;
