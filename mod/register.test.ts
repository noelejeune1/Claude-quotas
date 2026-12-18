import { expect, test } from 'claude-code/testing'
import { merge } from './hooks/register'

const NOW = Date.parse('2026-12-18T10:00:00Z')
const R = '2026-12-18T12:00:00Z'

test('une nouvelle lecture est enregistrée', async () => {
  const m = merge(null, [{ kind: 'five_hour', percentUsed: 23.5, resetsAt: R }], NOW)
  expect(m.windows.five_hour).toEqual({ percentUsed: 23.5, resetsAt: R, measuredAt: NOW })
})

test('une session inactive ne fait pas reculer le chiffre', async () => {
  const old = merge(null, [{ kind: 'five_hour', percentUsed: 60, resetsAt: R }], NOW)
  const m = merge(old, [{ kind: 'five_hour', percentUsed: 20, resetsAt: R }], NOW + 1000)
  expect(m.windows.five_hour?.percentUsed).toBe(60)
})

test('une nouvelle fenêtre remplace l’ancienne, même plus basse', async () => {
  const old = merge(null, [{ kind: 'five_hour', percentUsed: 90, resetsAt: R }], NOW)
  const m = merge(old, [{ kind: 'five_hour', percentUsed: 2, resetsAt: '2026-12-18T17:00:00Z' }], NOW + 3 * 3600_000)
  expect(m.windows.five_hour?.percentUsed).toBe(2)
})

test('une fenêtre déjà terminée est ignorée', async () => {
  const m = merge(null, [{ kind: 'seven_day', percentUsed: 50, resetsAt: '2026-12-01T00:00:00Z' }], NOW)
  expect(m.windows.seven_day).toBeUndefined()
})

test('les limites et le contexte sont écrits dans ~/.claude/claude-quota', async ($, on) => {
  const written: Record<string, string> = {}
  on('env.get', () => ({ value: '/home/test' }))
  on('clock.now', () => ({ value: NOW }))
  on('session.id', () => ({ value: 'abc' }))
  on('fs.read', () => ({ value: '' })) // pas encore de fichier
  on('fs.write', (_, e) => {
    written[e.path] = String(e.data)
    return { value: undefined }
  })
  on('session.measure', (_, e) => ({ changed: e.changed }))

  await $.session.measure({
    context: { window: 200000, tokens: 50000, percent: 25 },
    rateLimits: [{ kind: 'seven_day', percentUsed: 12, resetsAt: '2026-12-22T00:00:00Z' }],
    changed: ['rateLimits', 'context'],
  })

  const paths = Object.keys(written).sort()
  expect(paths.length).toBe(2)
  expect(paths[0]?.endsWith('/.claude/claude-quota/limits.json')).toBe(true)
  expect(paths[1]?.endsWith('/.claude/claude-quota/sessions/abc.json')).toBe(true)
})
