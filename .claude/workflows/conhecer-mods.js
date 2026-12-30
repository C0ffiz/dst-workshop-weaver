export const meta = {
  name: 'conhecer-mods',
  description: 'Estuda vários mods em paralelo, registra o que cada um faz e aponta os repetidos. Aceita uma lista de pastas de mods; sem ela, estuda até 8 mods ligados que ainda não têm memória.',
  phases: [{ title: 'Escolher' }, { title: 'Estudar' }, { title: 'Comparar' }],
}

const LIMIT = 8

phase('Escolher')
let mods = Array.isArray(args) ? args : null
if (!mods) {
  const pick = await agent(
    `Use ww_mods com enabled=true e, para cada mod, ww_mod_structure (campos memory e features). Devolva as pastas de até ${LIMIT} mods ligados com memory = 0 e features = 0, começando pelos que alteram mais lugares do jogo.`,
    { label: 'escolher', schema: { type: 'object', required: ['mods'], properties: { mods: { type: 'array', items: { type: 'string' } } } } },
  )
  mods = pick ? pick.mods.slice(0, LIMIT) : []
}
if (mods.length === 0) return 'Todos os mods ligados já foram estudados.'
log(`Estudando ${mods.length} mods`)

phase('Estudar')
const notes = await pipeline(mods, mod =>
  agent(
    `Siga ai/prompts/conhecer-mod.md para o mod "${mod}". Nas ferramentas ww_*, use agent "claude-code/estudo". Não edite nada. Termine com até 5 linhas: o que o jogador percebe, o que pesa, com o que pode brigar.`,
    { label: mod },
  ),
)

phase('Comparar')
return await agent(
  `Use ww_features_list sem mod e leia state/shared/mods-index.json. Diga ao jogador, em português simples: quais mods fazem a mesma coisa e qual manter, e quais disputam o mesmo lugar do jogo. Não desligue nada.\n\nResumos de agora:\n${notes.map((n, i) => `## ${mods[i]}\n${n ?? '(não terminou)'}`).join('\n\n')}`,
  { label: 'comparar' },
)
