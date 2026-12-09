import { Command } from 'commander'
import Schema from '@deepseek-ai/schemastery'
import { exitOnStdinEnd, parseCmdline } from '@deepseek-ai/dsh-cmdline'
import { routeConsoleToStderr } from './stdout-guard.mjs'

// The host serves the web application; stdout stays clean and every log line
// goes to stderr, where the shell reads it (including the `dsh web: <url>` line).
routeConsoleToStderr()

export const name = 'mygo-app-startup'
export const inject = ['cmdlineArgs', 'appExit', 'appReady']
export const Config = Schema.object({ profile: Schema.string().default('mygo') })

export function apply(ctx, config) {
  const program = new Command()
    .name(`dsh --profile ${config.profile}`)
    .description('Serve the DeepSeek Harness web application.')
    .action(() => {
      exitOnStdinEnd(ctx, 'mygo-app.stdin')
      ctx.provide('mygoAppStartup', { accepted: true })
    })
  parseCmdline(ctx, program)
}
