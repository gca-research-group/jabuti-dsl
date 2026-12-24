# Pedidos simultâneos e expiração — F05

O gerador em `01-language/br.edu.unijui.gca.jabuti/src/br/edu/unijui/gca/jabuti/generator/JabutiGenerator.xtend`
gera controle individual para os pedidos dos dois estudos de caso. Cada pedido
aceito possui identificação, instante informado da solicitação, carteira da
resposta, cláusula de resposta, temporizadores e estado próprios. A biblioteca
`EAI.sol` é reutilizada sem alterações: o vetor `timeout_C2` contém a configuração
dos termos e cada pedido recebe seus próprios temporizadores.

## Identificação e chamadas

O processo (ou seu monitor) fornece um `uint256 requestId` não nulo e único na
instância do contrato. O identificador precisa acompanhar a mensagem externa e
ser informado na resposta. Essa correlação com a mensagem real continua sendo
responsabilidade da integração; o contrato não extrai o identificador do XML.

As assinaturas geradas passam a ser:

```solidity
// Delivery Hiring
right_requestDelivery(uint256 requestId, uint32 accessDateTime, uint256[] memory messageContent_Number)
obligation_responseOrder(uint256 requestId, uint32 accessDateTime, uint256[] memory messageContent_Number)

// ORCID Updating
right_requestUpdate(uint256 requestId, uint32 accessDateTime, bool[] memory messageContent_onlyXPath_Boolean)
obligation_responseWorks(uint256 requestId, uint32 accessDateTime)
```

Os retornos continuam booleanos. Uma solicitação recusada pelas condições da
cláusula retorna `false` e não reserva o identificador. Depois que uma solicitação
é aceita, seu identificador não pode ser reutilizado, mesmo após o encerramento.
As assinaturas antigas não são compatíveis com esses contratos: os clientes
precisam acrescentar `requestId` como primeiro argumento.

## Estados e encerramento

| Código | Estado | Significado |
|---|---|---|
| 0 | `None` | Nenhum pedido aceito com esse identificador. |
| 1 | `Pending` | Solicitação aceita, aguardando resposta ou registro de expiração. |
| 2 | `Fulfilled` | Resposta avaliada e todas as condições atendidas. |
| 3 | `Violated` | Resposta avaliada no prazo, mas com condições de conteúdo não atendidas. |
| 4 | `Expired` | Resposta avaliada após o prazo, ou ausência registrada por `expireRequest`. |

Uma resposta avaliada encerra o pedido, inclusive quando viola uma condição.
Não é possível enviar outra resposta ou registrar outra expiração para o mesmo
pedido encerrado. Uma chamada que reverte não encerra o pedido. Respostas antes
do instante informado da solicitação também são recusadas.

A carteira da resposta é registrada na abertura do pedido. Uma troca posterior
da aplicação não transfere pedidos antigos à nova carteira. Conclua-os antes da
troca ou registre sua expiração quando aplicável.

## Prazos e monitoramento

`getRequest(requestId)` permite consultar estado, instante inicial, cláusula de
resposta, carteira e quantidade de temporizadores. `getRequestDeadline(requestId,
timeoutIndex)` consulta um prazo específico. Essas consultas são restritas às
partes do contrato. Os eventos `RequestOpened` e `RequestClosed` incluem a
identificação necessária para acompanhar pedidos concorrentes.

Os prazos de resposta usam o `accessDateTime` informado, como na implementação
anterior. Respostas exatamente no prazo ainda são aceitas. A verificação de
vigência das funções de cláusula continua usando `block.timestamp`.

Para registrar uma resposta ausente, uma das partes chama:

```solidity
expireRequest(uint256 requestId)
```

A função compara `block.timestamp` com os prazos individuais, exige que pelo
menos um deles tenha sido ultrapassado e encerra o pedido com `Expired`, emitindo
`failEvent` e `RequestClosed`. Ela continua disponível depois de `dueDate` para
permitir o registro de obrigações ainda pendentes. A passagem do tempo, sozinha,
não executa essa função. O monitor precisa enviar uma transação por uma carteira
do processo ou da aplicação; nenhuma permissão para uma terceira carteira é
criada automaticamente.

O instante informado e os valores de conteúdo precisam ser fornecidos de forma
confiável pela integração. A primeira transação que encerra o pedido prevalece;
evidência posterior de uma resposta não reabre um pedido expirado. A coordenação
do monitor com a coleta de respostas continua sendo uma premissa externa.

## Escopo

Esta implementação correlaciona uma cláusula de direito `request` com uma única
cláusula de obrigação `response` temporizada por contrato, permitindo muitos
pedidos simultâneos dessa dupla. A obrigação usa termos positivos combinados
com `AND`, como nos dois estudos de caso. O gerador rejeita múltiplas duplas
ambíguas e obrigações temporizadas com `OR` ou `NOT`, pois exigem uma relação ou
política de expiração adicional. A sintaxe `.jabuti` não foi alterada.

A cota temporal é consumida por solicitação aceita. Um pedido encerrado como
`Expired` pode restituir uma unidade na janela em que ela foi consumida, uma
única vez, tanto na resposta atrasada quanto em `expireRequest`. Uma resposta
no prazo com conteúdo inválido não restitui essa cota. Janelas posteriores são
renovadas normalmente, sem receber créditos de pedidos antigos. A política e
os testes de saldo estão descritos em [QUOTA_POLICY.md](QUOTA_POLICY.md).

## Executar os testes

Neste computador, as dependências e o compilador já estão no cache. Execute:

```sh
./tools/jabuti -Pevm verify
```

Ou use a tarefa **Jabuti: testar correlação de pedidos em EVM** no VS Code.
O perfil executa os testes Java, regenera os dois estudos de caso, compila os
contratos com Solidity `0.8.10+commit.fc410830`, sem otimização e com alvo London,
e executa os testes em uma cadeia local isolada Py-EVM. Nenhuma rede blockchain
externa ou conta com fundos reais é utilizada.

O relógio da EVM é controlado em 2026 para executar as especificações publicadas
sem alterar suas datas. Os retornos são observados por simulação `eth_call`;
eventos e estados são verificados em transações separadas efetivamente mineradas.
Os testes de reversão também enviam transações e verificam recibos com status 0.

O relatório reproduzível fica em
`maven/target/evm-request-correlation-results.json`, com os testes, configuração
do compilador e hashes dos fontes utilizados.

O mapa V1–V6 da tabela do artigo, os argumentos completos e o procedimento de
observação estão em [VALIDATION.md](VALIDATION.md). O perfil também gera
`evidence/functional-validation.json`, com os registros dos cenários selecionados.

Verificação realizada: nove testes Maven e 47 testes em EVM passaram sem falhas.
As saídas integrais em `02-models/src-gen/DeliveryHiring.sol` e
`02-models/src-gen/OrcidUpdating.sol` foram regeneradas e seus hashes conferidos
contra os fontes compilados e executados nessa bateria. As saídas de trabalho
também ficam em `maven/target/generated-contracts/`.

Em outro Linux x86_64, prepare o ambiente Python e o compilador antes do perfil:

```sh
python3 -m venv .maven-cache/evm-venv
.maven-cache/evm-venv/bin/python -m pip install -r tools/requirements-evm-lock.txt
curl --fail --location \
  'https://raw.githubusercontent.com/ethereum/solc-bin/gh-pages/linux-amd64/solc-linux-amd64-v0.8.10+commit.fc410830' \
  --output .maven-cache/solc-0.8.10
printf '%s  %s\n' c7effacf28b9d64495f81b75228fbf4266ac0ec87e8f1adc489ddd8a4dd06d89 .maven-cache/solc-0.8.10 | sha256sum -c -
chmod +x .maven-cache/solc-0.8.10
./tools/jabuti -Pevm verify
```

O lock de dependências registra o ambiente Python 3.13 utilizado nesta verificação.
O script de testes está em `tools/test_request_correlation.py`.
