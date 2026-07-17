-- Run: luajit tests/client_test.lua   (LuaJIT matches Ashita's runtime)
-- Stubs the socket/json modules so client.post's response handling can run
-- outside Ashita. Preloads must be registered BEFORE require('client').
package.path = './?.lua;../?.lua;' .. package.path;

local stub = {
    ok = 1,
    code = 200,
    body = '',
};

package.preload['socket.ssl.https'] = function()
    return {
        request = function(req)
            stub.lastReq = req;
            if stub.body ~= '' then
                req.sink(stub.body);
            end
            req.sink(nil);
            return stub.ok, stub.code;
        end,
    };
end

package.preload['socket.ltn12'] = function()
    return {
        source = { string = function(s) return s; end },
        sink = {
            table = function(t)
                return function(chunk)
                    if chunk then t[#t + 1] = chunk; end
                    return 1;
                end;
            end,
        },
    };
end

local decodeMap = {};
package.preload['json'] = function()
    return {
        encode = function() return '{}'; end,
        decode = function(s)
            local v = decodeMap[s];
            if v == nil then error('unparseable'); end
            return v;
        end,
    };
end

local client = require('client');
local harness = require('tests.harness');
local check, eq = harness.check, harness.eq;

local CFG = { endpoint = 'https://example.test', token = 'tok' };

check('non-200 with a JSON error body surfaces the server message', function()
    stub.ok, stub.code = 1, 400;
    stub.body = '{"error":"No character profile. Create one on the site."}';
    decodeMap[stub.body] = { error = 'No character profile. Create one on the site.' };
    local res, err = client.post(CFG, '/optimize', {});
    eq(res, nil);
    eq(err, 'No character profile. Create one on the site.');
end);

check('non-200 with an unparseable body falls back to the status code', function()
    stub.ok, stub.code = 1, 502;
    stub.body = '<html>Bad Gateway</html>';
    local res, err = client.post(CFG, '/optimize', {});
    eq(res, nil);
    eq(err, 'server returned 502');
end);

check('non-200 with JSON lacking an error string falls back to the status code', function()
    stub.ok, stub.code = 1, 500;
    stub.body = '{"detail":"boom"}';
    decodeMap[stub.body] = { detail = 'boom' };
    local res, err = client.post(CFG, '/optimize', {});
    eq(res, nil);
    eq(err, 'server returned 500');
end);

check('200 with a decodable body returns the decoded table', function()
    stub.ok, stub.code = 1, 200;
    stub.body = '{"sets":{}}';
    decodeMap[stub.body] = { sets = {} };
    local res, err = client.post(CFG, '/optimize', {});
    eq(err, nil);
    eq(type(res), 'table');
end);

check('transport failure returns the socket error', function()
    stub.ok, stub.code = nil, 'timeout';
    stub.body = '';
    local res, err = client.post(CFG, '/optimize', {});
    eq(res, nil);
    eq(err, 'timeout');
end);

check('verification defaults to peer with the bundled cafile from addon.path', function()
    stub.ok, stub.code, stub.body = 1, 200, '{"sets":{}}';
    decodeMap[stub.body] = { sets = {} };
    _G.addon = { path = 'C:\\Ashita\\addons\\psxi\\' };
    client.post(CFG, '/optimize', {});
    _G.addon = nil;
    eq(stub.lastReq.verify, 'peer');
    eq(stub.lastReq.cafile, 'C:\\Ashita\\addons\\psxi\\cacert.pem');
end);

check('verification stays peer (failing closed on nil cafile) outside Ashita', function()
    stub.ok, stub.code, stub.body = 1, 200, '{"sets":{}}';
    client.post(CFG, '/optimize', {});
    eq(stub.lastReq.verify, 'peer');
    eq(stub.lastReq.cafile, nil);
end);

check('an explicit cafile overrides the bundled one', function()
    stub.ok, stub.code, stub.body = 1, 200, '{"sets":{}}';
    _G.addon = { path = 'C:\\Ashita\\addons\\psxi\\' };
    client.post({ endpoint = CFG.endpoint, cafile = 'D:\\custom.pem' }, '/optimize', {});
    _G.addon = nil;
    eq(stub.lastReq.verify, 'peer');
    eq(stub.lastReq.cafile, 'D:\\custom.pem');
end);

check('ssl_verify=false disables verification entirely', function()
    stub.ok, stub.code, stub.body = 1, 200, '{"sets":{}}';
    client.post({ endpoint = CFG.endpoint, ssl_verify = false, cafile = 'D:\\custom.pem' }, '/optimize', {});
    eq(stub.lastReq.verify, 'none');
    eq(stub.lastReq.cafile, nil);
end);

harness.finish();
