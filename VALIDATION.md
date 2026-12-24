# Functional validation — supplementary material for Table 6

The manuscript's **V1–V6** identifiers refer to the representative automated
scenarios below. They summarise selected behaviours from 47 EVM tests
(25 `DeliveryTests`, 22 `OrcidTests`); they are not six additional tests.
The Maven profile also runs nine Java integration tests of the standalone
parser, validator and generator.

## Reproduce the evaluation

From this project's root, run:

```sh
./tools/jabuti -Pevm verify
```

Environment preparation and the locked dependencies are documented in
[MAVEN_VSCODE.md](MAVEN_VSCODE.md) and
[REQUEST_CORRELATION.md](REQUEST_CORRELATION.md). The EVM script is
[tools/test_request_correlation.py](tools/test_request_correlation.py).
It compiles the complete contracts with `solc 0.8.10+commit.fc410830`,
optimisation disabled and the London EVM target, then uses an isolated
`eth-tester`/Py-EVM chain. No external blockchain is contacted.

Every EVM test has its own chain and contract instance. The genesis timestamp is
`1780272000` (2026-06-01 00:00:00 UTC). The process deploys the contract with the
application's account as constructor argument; that application then invokes
`signContract()`. A controlled clock exercises the specifications' 2026 validity
period, deadlines and expiration after validity. Test timestamps are Unix seconds.

Valid requests use `requestId = 1` unless a scenario specifies another identifier:

| Contract | Request arguments | Valid response arguments |
|---|---|---|
| Delivery Hiring | `(requestId, timestamp, [1, 100])`: one address, 100 kg | `(requestId, timestamp, [15])`: 15 delivery days |
| ORCID Updating | `(requestId, timestamp, [true, true])`: both content predicates hold | `(requestId, timestamp)` |

The actual function names are `right_requestDelivery` / `obligation_responseOrder`
and `right_requestUpdate` / `obligation_responseWorks`. Request calls use the
process account; response calls use the application account. Expiration calls
use one of these parties, as recorded in the execution data.

## Map from table rows to executable tests

Method names below are qualified by `DeliveryTests` or `OrcidTests` in the JSON.

| Table ID | Executable tests | Coverage of the table's claim |
|---|---|---|
| V1 | `DeliveryTests.test_invalid_delivery_content_closes_the_request` | A timely 16-day response returns `false`, closes as `Violated`, leaves quota unchanged and has receipt status 1. |
| V2 | In both classes: `test_response_at_exact_deadline_is_accepted` and `test_overlapping_requests_keep_their_own_deadlines` | The first tests verify `true` / `Fulfilled` at the exact deadline. The overlapping-request tests verify `false` / `Expired` one second after the first request's deadline; a later request does not extend it. |
| V3 | In both classes: `test_responses_can_arrive_in_reverse_order` | Requests 1 and 2 are completed in order 2, 1; both reach `Fulfilled` individually. |
| V4 | In both classes: `test_duplicate_pending_id_is_rejected` | Reusing a pending identifier reverts with the stated reason and receipt status 0; the existing state and deadline remain unchanged. |
| V5 | In both classes: `test_missing_response_requires_explicit_expiration` | After the deadline, time passing alone leaves the request `Pending`; `expireRequest` returns `true`, records `Expired` and emits both named events. A repeated expiration reverts. |
| V6 | `DeliveryTests.test_missing_response_restores_credit_for_a_retry` | Exhaustion, expiration in the original window and an accepted retry produce the observed quota sequence `0 → 1 → 0`. |

### Exact representative inputs and preconditions

For V1–V5, the first request is reported at `t0 = 1780272100`.
Its deadline `D` is `1780272120` in Delivery and `1780272105` in ORCID.
Other message arguments use the valid values defined above.

- **V1:** request 1; response `(1, 1780272101, [16])`. The configured limit is
  15 days. Expected state: `Violated`; expected return: `false`. The stored
  Delivery quota remains 2 before and after this response.
- **V2, exact deadline:** request 1; response at the applicable `D`.
  Expected return: `true`; expected state: `Fulfilled`.
- **V2, late response:** request 1 at `t0`; request 2 at `t0 + 3`; response to
  request 1 at `D + 1`. Expected return: `false`; expected state of request 1:
  `Expired`. Request 2 remains `Pending` until its own timely response at `D + 2`.
- **V3:** request 1 at `t0`; request 2 at `t0 + 1`; response to 2 at `t0 + 2`;
  response to 1 at `t0 + 3`. Both responses are expected to return `true`, with
  each addressed request reaching `Fulfilled`.
- **V4:** request 1 at `t0`; repeat identifier 1 with timestamp `t0 + 1`.
  Expected reversion: `Request ID already used`; original state: `Pending`.
- **V5:** request 1 at `t0`; no response; `expireRequest(1)` is mined at `D + 2`.
  Expected return: `true`; state: `Expired`; events: `failEvent` and
  `RequestClosed(requestId=1, state=4)`.
- **V6:** Delivery requests 1, 2 and 3 all have reported time `1780272061`,
  within the minute `[1780272060, 1780272120)`. The quota reaches 0. Expiration
  of request 1 is mined at `1780272083`, after its deadline `1780272081` and
  inside its original window; quota becomes 1. Request
  `(4, 1780272084, [1, 100])` is accepted and quota returns to 0.

Reported operation times may differ from recording-block times. For example,
V6 records several operations reported in the same second through transactions
mined in separate blocks. Response checks use the supplied `accessDateTime`;
`expireRequest` uses its executing block's timestamp.

## Evidence and observation procedure

The complete current run is written to
`maven/target/evm-request-correlation-results.json`. A successful run also writes
the representative-case snapshot to
[evidence/functional-validation.json](evidence/functional-validation.json),
which can accompany the manuscript in the research repository.

Each snapshot includes compiler configuration, hashes of both Solidity sources
and `EAI.sol`, all passed test identifiers, and a `representativeCases` object
keyed by V1–V6. Each case contains its mapped test selectors, passed tests,
execution records and applicable quota observations.

Execution records include constructor and function arguments, caller and role,
expected and observed return or reversion, transaction hash, expected and observed
receipt status, mined block timestamp, decoded events and the addressed request's
observed state after the transaction. Quota observations record the configured
amount, remaining units and stored window boundary before and after operations.
These values are read using the compiler's storage layout; they are not derived
from the outcome text in the manuscript.

Boolean returns and reversion reasons are observed through `eth_call` simulations.
Events, receipts and state changes are observed on separate mined transactions.
Consequently, status 1 means the transaction completed; it can accompany a
contractual violation with a `false` return. A `true` return from expiration means
that expiration was recorded. Expected reversion transactions have status 0.

The Java integration results are written separately to
`maven/target/surefire-reports/`. The EVM snapshot is updated only when all EVM
tests and all V1–V6 mappings pass. Source hashes identify the exact contracts
associated with that snapshot.

## Scope

This evaluation checks the specified behaviours in the two generated contracts.
The expected outcomes follow the clauses, request-lifecycle rules and
[quota policy](QUOTA_POLICY.md). Passing these tests does not prove formal
semantic preservation, complete path coverage or correctness for every Jabuti
DSL specification. The tests assume that externally reported times and extracted
message values are supplied correctly by the integration.
