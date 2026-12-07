# IA Usage Bar

<img src="assets/AppIcon.svg" alt="Logo do IA Usage Bar" width="96">

Acompanhe as cotas do **Codex** e do **Claude Code** na barra de menus do macOS. O app consulta os dois serviços a cada minuto e calcula um orçamento diário para distribuir o saldo semanal até a renovação.

![Prévia da barra de menus do macOS com os indicadores do Codex e do Claude Code](docs/barra-de-menus.png)

*Prévia com valores ilustrativos. Codex à esquerda, Claude Code à direita.*

## Como ler os indicadores

| Serviço | Anel externo | Anel interno |
| --- | --- | --- |
| Codex | Saldo da cota semanal | Saldo da janela de 5 horas |
| Claude Code | Saldo da cota semanal | Saldo do orçamento diário estimado |

O traço branco marca o saldo ideal para o tempo que falta na janela. Clique em um ícone para ver o consumo, o saldo restante, a próxima renovação e o e-mail da conta, quando disponível. O botão de atualizar consulta a cota na hora. Um clique fora fecha o painel.

O orçamento diário é definido na primeira leitura válida do dia. O app divide o saldo semanal pelos dias de calendário restantes até a renovação e desconta o consumo registrado depois daquela leitura. A estimativa serve para planejar o uso.

## Compilar e abrir

Você precisa de **macOS 14 ou posterior** e das ferramentas de linha de comando do Xcode ou do Xcode instalado.

```sh
git clone https://github.com/sergio3065/ia-usage-bar.git
cd ia-usage-bar
./scripts/build-app.sh
open "dist/IA Usage Bar.app"
```

- **Codex** — entre com sua conta do ChatGPT no Codex local. O app também encontra o executável da extensão oficial do VS Code.
- **Claude Code** — entre no Claude Code para terminal, versão 2.1.326 ou posterior, para que o app possa consultar `/usage`. O painel também oferece a configuração opcional da linha de status para receber atualizações durante uma sessão compatível.

O histórico de cotas e orçamentos fica no Mac. O app consulta as sessões já autenticadas pelo Codex e pelo Claude Code.
