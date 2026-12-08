import { expect, mock, test } from 'claude-code/testing'

const AUTO = 'Blueprint approved.\nauto: clear gate stage-2-to-3 — type /clear, then /mi-continue'
const MANUAL =
  'Blueprint for `x` approved. **Recommended:** type `/clear`, then `/mi-continue` to enter stage 3 with a fresh main context.'
// What a turn really ended on (2026-10-20): the answer restated the gate line.
const RESTATED = '`game-project` is complete and archived.\n\nNext step: type `/clear`, then `/mi-continue` to start `table-ui`.'
// The stage-5-to-6 gate worded with "and then" (game-host-pending-work).
const AND_THEN = 'Review session is ready. Type `/clear`, and then `/mi-continue` to start it with a fresh main context.'
const QUOTED = 'The gate says: type /clear, then /mi-continue.\n' + 'Here is more explanation. '.repeat(80)
// The two /mi-scriptorium walkthroughs the hook cleared on 2026-12-05 with no
// cycle active: each quoted a gate sentence near its end.
const WALKTHROUGH_WORDINGS =
  'Finding 3 of 7 — clear-gate-trigger-fix (wording).\n\n' +
  'Problem: the hook missed a real gate because the final message said "and then". '.repeat(6) +
  '\n\nSuggested fix: let `GATE` match each of these wordings:\n' +
  '- type `/clear`, then `/mi-continue`\n' +
  '- type `/clear` then `/mi-continue`\n' +
  '- type `/clear`, and then `/mi-continue`\n\n' +
  'Reply `apply`, `skip` or `edit`.'
const WALKTHROUGH_EXPRESS =
  'Finding 5 of 7 — express-mode-auto-answers (clear gates).\n\n' +
  'Problem: the section does not say what an express clear gate prints. '.repeat(6) +
  '\n\nSuggested fix: add that, with `auto_clear` on, it prints the auto gate line, for example:\n\n' +
  '    auto: clear gate stage-5-to-6 — type /clear, then /mi-continue\n\n' +
  'Reply `apply`, `skip` or `edit`.'
const CONTINUE = 'millwright-inspector-development-machine:mi-continue'
const ROOT = '/work/project'

// What `quest.sh has-active` answers: an exit code (0 = a cycle is active),
// 'throw' when it cannot run, or an exit code chosen from the check's env.
type Cycle = number | 'throw' | ((env: Record<string, string>) => number)

// Records every command the hook runs and every cycle check it makes.
function rig(on: any, cycle: Cycle = 0) {
  const ran: string[] = []
  const checks: { argv: string[]; cwd?: string; env: Record<string, string> }[] = []
  const clock = mock.clock(on)
  on('turn.complete', (_: unknown, e: any) => ({ text: e.answer }))
  on('session.root', () => ({ value: ROOT }))
  on('command.run', (_: unknown, e: any) => {
    ran.push(e.command)
    return { text: '' }
  })
  on('process.run', (_: unknown, e: any) => {
    const env = { ...(e.init?.env ?? {}) }
    checks.push({ argv: [...e.argv], cwd: e.init?.cwd, env })
    if (cycle === 'throw') throw new Error('bash not found')
    const exitCode = typeof cycle === 'function' ? cycle(env) : cycle
    return { value: { exitCode, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  return { ran, checks, clock }
}

for (const [name, answer, expected] of [
  ['auto gate clears, then continues', AUTO, ['clear', CONTINUE]],
  ['manual gate clears, then continues', MANUAL, ['clear', CONTINUE]],
  ['a restated gate clears, then continues', RESTATED, ['clear', CONTINUE]],
  ['an "and then" gate clears, then continues', AND_THEN, ['clear', CONTINUE]],
  ['a quoted gate in a long answer does nothing', QUOTED, []],
  ['plain text does nothing', 'All done.', []],
] as const) {
  test(name, async ($, on) => {
    const { ran, clock } = rig(on)
    await $.turn.complete({ answer, durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' })
    await clock.advance(1000)
    expect(ran).toEqual(expected)
  })
}

for (const [name, answer, cycle] of [
  ['a quoted list of gate wordings does nothing outside a cycle', WALKTHROUGH_WORDINGS, 1],
  ['a quoted express gate line does nothing outside a cycle', WALKTHROUGH_EXPRESS, 1],
  ['the auto gate line does nothing outside a cycle', AUTO, 1],
  ['the auto gate line does nothing when the cycle check fails to run', AUTO, 'throw'],
] as const) {
  test(name, async ($, on) => {
    const { ran, checks, clock } = rig(on, cycle)
    await $.turn.complete({ answer, durationMs: 1, isAborted: false, turnId: 't4', reason: 'answer' })
    await clock.advance(1000)
    expect(checks.length).toBeGreaterThan(0) // the gate matched; the check said no
    expect(ran).toEqual([])
  })
}

test('the cycle check runs quest.sh has-active from the project folder', async ($, on) => {
  const { checks, clock } = rig(on)
  await $.turn.complete({ answer: AUTO, durationMs: 1, isAborted: false, turnId: 't5', reason: 'answer' })
  await clock.advance(1000)
  expect(checks.length).toBe(1)
  const [check] = checks
  if (!check) throw new Error('the hook made no cycle check')
  const [cmd, script, arg] = check.argv
  expect(cmd).toBe('bash')
  expect(script?.endsWith('/scripts/quest.sh')).toBe(true)
  expect(arg).toBe('has-active')
  expect(check.cwd).toBe(ROOT)
  expect(check.env.MI_DATA_ROOT).toBeUndefined()
})

test('a data_root setting naming another folder does not hide the cycle', { options: { data_root: 'table' } }, async ($, on) => {
  const { ran, clock } = rig(on, env => (env.MI_DATA_ROOT === undefined ? 0 : 1))
  await $.turn.complete({ answer: AUTO, durationMs: 1, isAborted: false, turnId: 't6', reason: 'answer' })
  await clock.advance(1000)
  expect(ran).toEqual(['clear', CONTINUE])
})

test('the data_root setting is tried when the project folder has no cycle', { options: { data_root: '.mi' } }, async ($, on) => {
  const { ran, checks, clock } = rig(on, env => (env.MI_DATA_ROOT === '.mi' ? 0 : 1))
  await $.turn.complete({ answer: AUTO, durationMs: 1, isAborted: false, turnId: 't7', reason: 'answer' })
  await clock.advance(1000)
  expect(checks.map(c => c.env.MI_DATA_ROOT)).toEqual([undefined, '.mi'])
  expect(ran).toEqual(['clear', CONTINUE])
})

test('a subagent turn never clears', async ($, on) => {
  const { ran, clock } = rig(on)
  await $.turn.complete({ answer: AUTO, durationMs: 1, isAborted: false, turnId: 't2', reason: 'answer', agentId: 'a1' })
  await clock.advance(1000)
  expect(ran).toEqual([])
})

test('auto_clear off does nothing', { options: { auto_clear: false } }, async ($, on) => {
  const { ran, clock } = rig(on)
  await $.turn.complete({ answer: AUTO, durationMs: 1, isAborted: false, turnId: 't3', reason: 'answer' })
  await clock.advance(1000)
  expect(ran).toEqual([])
})
