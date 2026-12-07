import type { Register } from 'claude-code'

// A clear gate ends a turn with "type `/clear`, then `/mi-continue`" (manual:
// "**Recommended:** type ..."; auto mode: "auto: clear gate <gate> — type ...").
// Claude Code does not run built-in commands for model text, so this hook runs
// /clear itself when the turn ends, then /mi-continue, auto mode or not.
// "and then" counts too: a final message sometimes words the gate that way.
const GATE = /type\s+`?\/clear`?\s*,?\s*(?:and\s+)?then\s+`?\/mi-continue`?/i
const CONTINUE = 'millwright-inspector-development-machine:mi-continue'

// Only the tail counts: an answer that quotes a gate and then goes on is not one.
const TAIL = 1200

export const register: Register = (on, options) => {
  on('turn.complete', async ($, e, next) => {
    const done = await next(e)
    if (e.agentId !== undefined || e.reason !== 'answer') return done
    if (options.auto_clear === false) return done

    const tail = e.answer.slice(-TAIL)
    if (!GATE.test(tail)) return done

    // The plugin prints its gates only while a quest cycle is active, so a gate
    // sentence outside one is a quote. `quest.sh has-active` runs from the
    // project folder as the commands run it; the `data_root` setting is tried
    // only after that, because it is user-wide and can name another project's
    // folder (1.15.1). Exit 0 either way is a cycle; any other exit, or a
    // failure to run, is none.
    const cycleActive = async (): Promise<boolean> => {
      try {
        const argv = ['bash', `${$.plugin.root}/scripts/quest.sh`, 'has-active']
        const cwd = await $.session.root()
        const envs: Record<string, string>[] = [{}]
        if (typeof options.data_root === 'string' && options.data_root) {
          envs.push({ MI_DATA_ROOT: options.data_root })
        }
        for (const env of envs) {
          const ran = await $.process.run(argv, { cwd, env, timeoutMs: 10_000 }).catch(() => null)
          if (ran?.exitCode === 0) return true
        }
      } catch {}
      return false
    }

    // $.command.run is refused inside a hook the turn waits on, so run it after.
    $.clock.after(500, async () => {
      if (!(await cycleActive())) return
      await $.command.run({ command: 'clear', args: '' })
      await $.command.run({ command: CONTINUE, args: '' })
    })
    return done
  }).catch(($, e, next) => next(e))
}
