require('common');
local json = require('json');

local files = {};

local function installPath()
    return AshitaCore:GetInstallPath();
end

function files.storePath(charName)
    return string.format('%sconfig\\addons\\psxi\\%s_psxi_dynamic.json', installPath(), charName);
end

-- Must land where gFunc.LoadFile searches (LuAshitacast func.lua): the profile
-- directory is keyed by player name AND server id, not name alone.
function files.companionPath(charName, playerId)
    return string.format('%sconfig\\addons\\luashitacast\\%s_%u\\%s_psxi_dynamic.lua',
        installPath(), charName, playerId, charName);
end

local function parentDir(path)
    return path:match('^(.*)\\[^\\]*$');
end

-- Writes via temp + rename so a crash mid-write cannot leave the profile
-- loading a truncated companion. Windows rename will not clobber, hence the
-- remove first.
function files.write(path, contents)
    local dir = parentDir(path);
    if dir ~= nil and not ashita.fs.exists(dir) then
        ashita.fs.create_directory(dir);
    end

    local tmp = path .. '.tmp';
    local f, err = io.open(tmp, 'wb');
    if f == nil then
        return false, tostring(err);
    end
    f:write(contents);
    f:close();

    if ashita.fs.exists(path) then
        ashita.fs.remove(path);
    end
    if not ashita.fs.rename(tmp, path) then
        ashita.fs.remove(tmp);
        return false, 'could not replace ' .. path;
    end
    return true, nil;
end

function files.readStore(path)
    if not ashita.fs.exists(path) then
        return nil;
    end
    local f = io.open(path, 'rb');
    if f == nil then return nil; end
    local raw = f:read('*a');
    f:close();

    local decoded = nil;
    local ok = pcall(function()
        decoded = json.decode(raw);
    end);
    if not ok or type(decoded) ~= 'table' then
        return nil;
    end
    return decoded;
end

function files.writeStore(path, data)
    return files.write(path, json.encode(data));
end

return files;
