import { expect, test } from 'claude-code/testing'
import { merge, track } from './hooks/register'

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

  const names = Object.keys(written).map(p => p.split('/.claude/claude-quota/')[1]).sort()
  expect(names).toEqual(['history.json', 'limits.json', 'sessions/abc.json'])
})

test('la consommation du jour additionne les hausses, remise à zéro comprise', async () => {
  const w = (percentUsed: number, resetsAt: string) => ({ percentUsed, resetsAt, measuredAt: NOW })
  let h = track({ days: {} }, w(10, R), '2026-12-18')
  h = track(h, w(14, R), '2026-12-18')
  h = track(h, w(3, '2026-12-25T12:00:00Z'), '2026-12-18')
  expect(h.days['2026-12-18']).toBe(7)
})

// Réinitialisation anticipée (ex. réinitialisation offerte) : la consommation retombe avant l'heure prévue.
for (const [nom, date] of [
  ['même date de remise à zéro', R],
  ['nouvelle date, plus tard', '2026-12-18T15:00:00Z'],
  ['nouvelle date, plus tôt', '2026-12-18T11:00:00Z'],
] as const) {
  test(`réinitialisation anticipée (${nom}) : la nouvelle valeur l’emporte`, async ($, on) => {
    let file = JSON.stringify({ updatedAt: NOW - 60_000, windows: { five_hour: { percentUsed: 90, resetsAt: R, measuredAt: NOW - 60_000 } } })
    on('env.get', () => ({ value: '/home/test' }))
    on('clock.now', () => ({ value: NOW }))
    on('session.id', () => ({ value: 'abc' }))
    on('fs.read', (_, e) => ({ value: e.path.endsWith('limits.json') ? file : '' }))
    on('fs.write', (_, e) => {
      if (e.path.endsWith('limits.json')) file = e.text
      return { value: undefined }
    })
    on('session.measure', (_, e) => ({ changed: e.changed }))

    await $.session.measure({
      context: { window: 200000 },
      rateLimits: [{ kind: 'five_hour', percentUsed: 0, resetsAt: date }],
      changed: ['rateLimits'],
    })

    expect(JSON.parse(file).windows.five_hour.percentUsed).toBe(0)
    expect(JSON.parse(file).windows.five_hour.resetsAt).toBe(date)
  })
}

test('après une réinitialisation, une session inactive ne ramène pas l’ancien chiffre', async ($, on) => {
  let file = JSON.stringify({ updatedAt: NOW, windows: { five_hour: { percentUsed: 1, resetsAt: R, measuredAt: NOW } } })
  on('env.get', () => ({ value: '/home/test' }))
  on('clock.now', () => ({ value: NOW + 1000 }))
  on('session.id', () => ({ value: 'vieille' }))
  on('fs.read', (_, e) => ({ value: e.path.endsWith('limits.json') ? file : '' }))
  on('fs.write', (_, e) => {
    if (e.path.endsWith('limits.json')) file = e.text
    return { value: undefined }
  })
  on('session.measure', (_, e) => ({ changed: e.changed }))

  // seul le contexte a bougé : ces limites sont celles d'avant, pas une nouvelle réponse
  await $.session.measure({
    context: { window: 200000, tokens: 1000, percent: 1 },
    rateLimits: [{ kind: 'five_hour', percentUsed: 90, resetsAt: R }],
    changed: ['context'],
  })

  expect(JSON.parse(file).windows.five_hour.percentUsed).toBe(1)
  expect(JSON.parse(file).windows.five_hour.measuredAt).toBe(NOW)
})

test('réinitialisation anticipée : la consommation du jour repart de la nouvelle valeur', async () => {
  const w = (percentUsed: number) => ({ percentUsed, resetsAt: R, measuredAt: NOW })
  let h = track({ days: {} }, w(40), '2026-12-18')
  h = track(h, w(80), '2026-12-18')
  h = track(h, w(3), '2026-12-18') // réinitialisation
  h = track(h, w(10), '2026-12-18')
  expect(h.days['2026-12-18']).toBe(50)
  h = track(h, w(9), '2026-12-18') // petit écart entre deux sessions : pas une réinitialisation
  expect(h.days['2026-12-18']).toBe(50)
})
