import type { EngineInterface, Register, SessionMeasureInput } from 'claude-code'

// Claude Quota : « connecteur ». Claude Code connaît les vraies limites du compte (fenêtres 5 h et 7 j,
// telles que renvoyées par l'API) et le remplissage du contexte. Ce module les écrit dans
// ~/.claude/claude-quota/, que l'app lit. Aucun appel réseau, aucun accès aux identifiants.

export type Win = { percentUsed: number; resetsAt?: string; measuredAt: number }
export type Limits = { updatedAt: number; windows: Record<string, Win> }

/** Deux heures de remise à zéro désignent la même fenêtre si elles diffèrent de moins de 5 minutes. */
const SAME_WINDOW_MS = 5 * 60_000

/**
 * Fusionne la lecture de cette session avec le fichier existant. Les limites sont celles du compte, et
 * plusieurs sessions écrivent le même fichier : une session restée inactive ne doit pas faire reculer
 * le chiffre. Dans une même fenêtre la consommation ne fait qu'augmenter.
 */
export function merge(old: Limits | null, rates: SessionMeasureInput['rateLimits'], now: number): Limits {
  const windows: Record<string, Win> = { ...(old?.windows ?? {}) }
  for (const r of rates) {
    const reset = r.resetsAt ? Date.parse(r.resetsAt) : NaN
    if (Number.isFinite(reset) && reset <= now) continue // lecture d'une fenêtre déjà terminée
    const prev = windows[r.kind]
    const prevReset = prev?.resetsAt ? Date.parse(prev.resetsAt) : NaN
    if (prev && Number.isFinite(reset) && Number.isFinite(prevReset)) {
      if (reset < prevReset - SAME_WINDOW_MS) continue // fenêtre plus ancienne
      if (Math.abs(reset - prevReset) <= SAME_WINDOW_MS && r.percentUsed < prev.percentUsed) continue
    }
    windows[r.kind] = { percentUsed: r.percentUsed, resetsAt: r.resetsAt, measuredAt: now }
  }
  return { updatedAt: now, windows }
}

/** Consommation de la limite hebdomadaire, jour par jour : somme des hausses entre deux mesures. */
export type History = { last?: Win; days: Record<string, number> }

export function track(h: History, w: Win, day: string): History {
  const last = h.last
  let added = 0
  if (last) {
    const sameWindow = Math.abs(Date.parse(w.resetsAt ?? '') - Date.parse(last.resetsAt ?? '')) <= SAME_WINDOW_MS
    added = sameWindow ? Math.max(0, w.percentUsed - last.percentUsed) : w.percentUsed
  }
  const days = { ...h.days, [day]: Math.round(((h.days[day] ?? 0) + added) * 10) / 10 }
  const kept = Object.fromEntries(Object.entries(days).sort().slice(-14))
  return { last: w, days: kept }
}

/** Jour local AAAA-MM-JJ. */
export function dayOf(ms: number): string {
  const d = new Date(ms)
  const two = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`
}

async function readJson<T>($: EngineInterface, path: string): Promise<T | null> {
  try {
    return JSON.parse(String(await $.fs.read(path))) as T
  } catch {
    return null // pas encore de fichier
  }
}

/** Tour en cours ou terminé, pour l'affichage du temps dans l'app. */
async function saveTurn($: EngineInterface, turn: { state: 'running' | 'done'; durationMs?: number }): Promise<void> {
  try {
    const home = await $.env.get('HOME')
    if (!home) return
    const dir = `${home}/.claude/claude-quota`
    const now = await $.clock.now()
    const id = await $.session.id()
    const cwd = await $.session.cwd()
    await $.fs.write(
      `${dir}/turns/${id}.json`,
      JSON.stringify({ sessionId: id, project: cwd.split('/').pop(), updatedAt: now, ...turn }),
    )
    if (turn.state === 'done' && turn.durationMs !== undefined) {
      const past = (await readJson<number[]>($, `${dir}/durations.json`)) ?? []
      await $.fs.write(`${dir}/durations.json`, JSON.stringify([...past, turn.durationMs].slice(-30)))
    }
  } catch {
    // l'enregistrement ne doit jamais gêner la session
  }
}

type Reading = Pick<SessionMeasureInput, 'context' | 'rateLimits'>

async function save($: EngineInterface, u: Reading): Promise<void> {
  try {
    const home = await $.env.get('HOME')
    if (!home) return
    const dir = `${home}/.claude/claude-quota`
    const now = await $.clock.now()

    if (u.rateLimits.length > 0) {
      const old = await readJson<Limits>($, `${dir}/limits.json`)
      const merged = merge(old, u.rateLimits, now)
      await $.fs.write(`${dir}/limits.json`, JSON.stringify(merged))
      const week = merged.windows.seven_day
      if (week) {
        const h = (await readJson<History>($, `${dir}/history.json`)) ?? { days: {} }
        await $.fs.write(`${dir}/history.json`, JSON.stringify(track(h, week, dayOf(now))))
      }
    }

    if (u.context.tokens !== undefined) {
      const id = await $.session.id()
      await $.fs.write(
        `${dir}/sessions/${id}.json`,
        JSON.stringify({
          sessionId: id,
          updatedAt: now,
          percent: u.context.percent,
          tokens: u.context.tokens,
          window: u.context.window,
        }),
      )
    }
  } catch {
    // l'enregistrement ne doit jamais gêner la session
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    await save($, await $.session.usage())
    return result
  })

  // Les tours des sous-agents (agentId) font partie du tour principal : on ne suit que lui.
  on('turn.start', async ($, e, next) => {
    if (!e.agentId) await saveTurn($, { state: 'running' })
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    if (!e.agentId) await saveTurn($, { state: 'done', durationMs: e.durationMs })
    return next(e)
  })

  on('session.measure', async ($, e, next) => {
    await save($, e)
    return next(e)
  })
}
