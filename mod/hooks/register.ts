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

type Reading = Pick<SessionMeasureInput, 'context' | 'rateLimits'>

async function save($: EngineInterface, u: Reading): Promise<void> {
  try {
    const home = await $.env.get('HOME')
    if (!home) return
    const dir = `${home}/.claude/claude-quota`
    const now = await $.clock.now()

    if (u.rateLimits.length > 0) {
      let old: Limits | null = null
      try {
        old = JSON.parse(String(await $.fs.read(`${dir}/limits.json`))) as Limits
      } catch {
        old = null // pas encore de fichier
      }
      await $.fs.write(`${dir}/limits.json`, JSON.stringify(merge(old, u.rateLimits, now)))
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

  on('session.measure', async ($, e, next) => {
    await save($, e)
    return next(e)
  })
}
