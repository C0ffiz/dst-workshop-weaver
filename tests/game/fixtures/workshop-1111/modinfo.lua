name = "Relógio de Bolso"
description = "Mostra a hora do dia e a estação num cantinho da tela.\n\nFunciona em qualquer servidor.\nClique com o botão direito para mover o painel."
author = "Exemplo"
version = "1.0.0"
api_version = 10
dst_compatible = true
client_only_mod = true
all_clients_require_mod = false
configuration_options = {
    { name = "LADO", label = "Lado da tela", options = { { description = "Esquerda", data = "l" }, { description = "Direita", data = "r" } }, default = "r" },
}
