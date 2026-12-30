export const meta = {
  name: 'conhecer-mods',
  description: 'Studies several mods in parallel, records what each one does and points out the repeated ones. Takes a list of mod folders; without it, studies up to 8 mods that are on and have no memory yet.',
  phases: [{ title: 'Choose' }, { title: 'Study' }, { title: 'Compare' }],
}

const LIMIT = 8

phase('Choose')
let mods = Array.isArray(args) ? args : null
if (!mods) {
  const pick = await agent(
    `Use ww_mods with enabled=true and, for each mod, ww_mod_structure (the memory and features fields). Return the folders of up to ${LIMIT} mods that are on with memory = 0 and features = 0, starting with the ones that change the most places in the game.`,
    { label: 'choose', schema: { type: 'object', required: ['mods'], properties: { mods: { type: 'array', items: { type: 'string' } } } } },
  )
  mods = pick ? pick.mods.slice(0, LIMIT) : []
}
if (mods.length === 0) return 'All the mods that are on have already been studied.'
log(`Studying ${mods.length} mods`)

phase('Study')
const notes = await pipeline(mods, mod =>
  agent(
    `Follow ai/prompts/conhecer-mod.md for the mod "${mod}". In the ww_* tools, use agent "claude-code/estudo". Do not edit anything. End with up to 5 lines: what the player notices, what weighs, what it may clash with.`,
    { label: mod },
  ),
)

phase('Compare')
return await agent(
  `Use ww_features_list without a mod and read state/shared/mods-index.json. Tell the player, in plain words and in their language: which mods do the same thing and which one to keep, and which ones fight over the same place in the game. Do not turn anything off.\n\nSummaries from now:\n${notes.map((n, i) => `## ${mods[i]}\n${n ?? '(did not finish)'}`).join('\n\n')}`,
  { label: 'compare' },
)
