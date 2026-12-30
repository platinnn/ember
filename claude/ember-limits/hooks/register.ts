import type { EngineInterface, Register, SessionRateLimit } from 'claude-code'

// For the Ember Touch Bar app. Saves only numbers, to files on this Mac:
//   limits.json        the plan's 5-hour and weekly percentages, and when they reset
//   memory/<session>   how full this session's context window is, in percent
const folder = async ($: EngineInterface) => {
  const home = await $.env.get('HOME')
  return home ? `${home}/Library/Application Support/Ember` : undefined
}

async function saveLimits($: EngineInterface, limits: readonly SessionRateLimit[]) {
  const to = await folder($)
  const windows = limits.filter(l => l.kind === 'five_hour' || l.kind === 'seven_day')
  if (!to || windows.length === 0) return
  const body = Object.fromEntries(windows.map(l => [l.kind, { percentUsed: l.percentUsed, resetsAt: l.resetsAt }]))
  await $.fs.write(`${to}/limits.json`, JSON.stringify(body))
}

async function saveMemory($: EngineInterface, percent: number | undefined) {
  const to = await folder($)
  const id = await $.session.id()
  if (!to || percent === undefined || !/^[0-9a-f-]{36}$/i.test(id)) return
  await $.fs.write(`${to}/memory/${id}`, String(percent))
}

export const register: Register = on => {
  on('session.measure', async ($, e, next) => {
    // A context change means a reply just came in, so its limits are fresh even if they read the same.
    if (e.changed.includes('rateLimits') || e.changed.includes('context')) await saveLimits($, e.rateLimits)
    if (e.changed.includes('context')) await saveMemory($, e.context.percent)
    return next(e)
  }).catch(($, e, next) => next(e))
}
