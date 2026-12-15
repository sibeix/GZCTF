import assert from 'node:assert/strict'
import test from 'node:test'
import { parseAdditionalPorts } from '../src/utils/ChallengePorts.ts'

test('blank means primary only, and the port order is stable', () => {
  assert.deepEqual(parseAdditionalPorts('  ', 80), [])
  assert.deepEqual(parseAdditionalPorts(' 443，8000, 22 65535 ', 80), [443, 8000, 22, 65535])
})

test('reject invalid, duplicate or excessive ports', () => {
  for (const value of ['80', '443 0443', '0', '65536', '1.2', '-1', '1e3', 'HTTP', '1,']) {
    assert.equal(parseAdditionalPorts(value, 80), null)
  }
  const ports = Array.from({ length: 16 }, (_, i) => i + 1)
  assert.equal(parseAdditionalPorts(ports.join(' '), 80), null)
  assert.deepEqual(parseAdditionalPorts(ports.slice(1).join(' '), 80), ports.slice(1))
})
