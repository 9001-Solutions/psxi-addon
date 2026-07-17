require('common');
local settings = require('settings');

-- The token is account-scoped and lives here, never in the generated
-- luashitacast profile - profiles are meant to be shared.
local defaults = T{
    endpoint = '',
    site = 'https://www.psxi.gg',
    token = '',
    -- Unset means the cacert.pem bundled with the addon; set an absolute PEM
    -- path to override it.
    cafile = '',
    -- Turning this off means the server is NOT authenticated and a network
    -- attacker can capture the bearer token and forge responses. Only for
    -- setups where verification cannot work (HTTPS-inspecting antivirus or
    -- corporate proxies that re-sign traffic).
    ssl_verify = true,
};

local config = {};

local data = settings.load(defaults, 'psxi');

function config.get()
    return data;
end

function config.hasToken()
    return data.token ~= nil and data.token ~= '';
end

function config.setToken(token)
    data.token = token or '';
    settings.save('psxi');
end

function config.setEndpoint(url)
    data.endpoint = url or '';
    settings.save('psxi');
end

function config.setSslVerify(on)
    data.ssl_verify = on and true or false;
    settings.save('psxi');
end

return config;
