'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const script = fs.readFileSync(process.argv[2], 'utf8');
const baseline = {
  reason: 'connect', TUNIDX: '42', VPNGATEWAY: '192.0.2.2',
  INTERNAL_IP4_ADDRESS: '10.0.0.2', INTERNAL_IP4_NETMASK: '255.255.255.0',
  INTERNAL_IP4_DNS: '10.0.0.53', INTERNAL_IP4_MTU: '1400',
  CISCO_SPLIT_INC: '1', CISCO_SPLIT_INC_0_ADDR: '10.0.0.0',
  CISCO_SPLIT_INC_0_MASK: '255.255.255.0', CISCO_SPLIT_INC_0_MASKLEN: '24',
};
function run(overrides) {
  const variables = { ...baseline, ...overrides };
  const commands = [];
  let exit;
  const context = { WScript: {
    FullName: 'C:\\Windows\\System32\\cscript.exe',
    CreateObject(name) {
      assert.equal(name, 'WScript.Shell');
      return {
        Environment: () => key => variables[key] || '',
        ExpandEnvironmentStrings: () => 'cmd.exe',
        Exec(cmd) {
          commands.push(cmd);
          assert.match(cmd, /^"C:\\Windows\\System32\\(?:route|netsh)\.exe" /);
          return { StdIn: { Close() {} }, StdOut: { ReadAll: () => '0.0.0.0 0.0.0.0 192.0.2.1' }, ExitCode: 0 };
        }
      };
    },
    echo() { throw Error('unexpected script logging'); },
    Quit(code) { exit = code; throw 'exit'; }
  }};
  try { vm.runInNewContext(script, context, { timeout: 2000 }); }
  catch (error) { if (error !== 'exit') throw error; }
  return { exit, commands };
}
const ok = run({ LOG2FILE: 'true' });
assert.equal(ok.exit, 0);
assert.ok(ok.commands.length > 5);
assert.equal(run({ reason: 'disconnect' }).exit, 0);
for (const [key, value] of Object.entries({
  INTERNAL_IP4_ADDRESS: '10.0.0.2&calc',
  INTERNAL_IP4_DNS: '10.0.0.53 | calc',
  INTERNAL_IP4_NETMASK: '255.255.255.0\r\ncalc',
  VPNGATEWAY: '%PATH%',
  TUNIDX: '42 store=persistent',
  CISCO_SPLIT_INC_0_ADDR: '10.0.0.0 && calc',
  INTERNAL_IP6_ADDRESS: '2001:db8::1 & calc',
  CISCO_SPLIT_INC: '5000'
})) {
  const result = run({ [key]: value });
  assert.equal(result.exit, 87, key);
  assert.equal(result.commands.length, 0, key);
}
console.log('Routing script command isolation and invalid input checks passed');
