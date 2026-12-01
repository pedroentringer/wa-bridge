# WA Bridge

App de barra de menus para macOS (sem ícone no Dock) que recebe mensagens de WhatsApp por uma API
local, mostra cada uma num popup para aprovar, editar ou recusar e, aprovada, envia pelo WhatsApp
instalado no Mac.

Feito para a cadência comercial automática do Meu Rastreio: o agente enfileira, uma pessoa aprova.

## Como funciona

1. Um script faz `POST /messages` com o lead, o telefone e o texto.
2. O app toca um som e abre o popup com o contato, o contexto e a mensagem editável.
3. **Enviar** (⌘↩): abre a conversa por `whatsapp://send`, confere pela Acessibilidade que o texto
   está na caixa de mensagem, clica em enviar e confere que a caixa esvaziou.
   **Depois** (Esc) deixa na fila; **Recusar** pede um motivo opcional.
4. O script consulta o resultado (`GET /messages?unacked=1`), registra onde precisar e confirma
   com `POST /messages/{id}/ack`.

Número sem WhatsApp: o app fecha o aviso do WhatsApp e devolve a falha `Número sem WhatsApp`.

## API

Só em `127.0.0.1:47823`. Toda rota (menos `/health`) exige `Authorization: Bearer <token>`.
Pedidos com cabeçalho `Origin` (navegador) são recusados. Na primeira execução o app cria
`~/.config/meu-rastreio/wa-bridge.env` (permissão 600) com `WA_BRIDGE_URL` e `WA_BRIDGE_TOKEN`.

| Método | Rota | O que faz |
| --- | --- | --- |
| GET | `/health` | `{ok, accessibility, pending, version}` |
| POST | `/messages` | Enfileira `{phone, text, leadId?, leadName?, company?, contactName?, context?, link?, kind?}` |
| GET | `/messages?status=&unacked=1&leadId=` | Lista |
| GET | `/messages/{id}` | Uma mensagem |
| POST | `/messages/{id}/ack` | Marca como processada pelo script |
| DELETE | `/messages/{id}` | Cancela se ainda estiver pendente |
| GET | `/debug/whatsapp` | Elementos da barra de mensagem do WhatsApp (diagnóstico) |

Status: `pending`, `sending`, `sent`, `rejected`, `failed`, `cancelled`. Mensagem aprovada traz
`finalText` e `edited`; recusada traz `rejectReason`; falha traz `error`.

A fila fica em `~/Library/Application Support/WABridge/queue.json`.

## Build

Precisa do Xcode (Swift 5.10+) e macOS 14+.

```bash
./scripts/build-app.sh            # gera build/WA Bridge.app
./scripts/build-app.sh --install  # copia para ~/Applications e abre
```

Depois de instalar, libere o **WA Bridge** em Ajustes do Sistema > Privacidade e Segurança >
Acessibilidade. A assinatura é ad hoc: **a cada build novo a permissão precisa ser religada**.

Para revisar o visual do popup sem abrir o app:

```bash
.build/release/WABridge --preview /tmp/popup.png dark
```

No menu do app: lista de pendentes, estado da Acessibilidade e "Abrir ao iniciar sessão".
