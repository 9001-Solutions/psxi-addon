local harness = {};

local failures = 0;

function harness.check(name, fn)
    local ok, err = pcall(fn);
    if ok then
        print('ok   - ' .. name);
    else
        failures = failures + 1;
        print('FAIL - ' .. name);
        print('       ' .. tostring(err));
    end
end

-- level 2 so a failure points at the caller's assertion, not at this file.
function harness.eq(a, b, msg)
    if a ~= b then
        error(string.format('%s\n  expected: %s\n  actual:   %s',
            msg or 'mismatch', tostring(b), tostring(a)), 3);
    end
end

function harness.finish()
    print('');
    if failures > 0 then
        print(string.format('%d test(s) failed', failures));
        os.exit(1);
    end
    print('all tests passed');
end

return harness;
