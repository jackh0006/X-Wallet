# 007: Fail closed on ambiguous cold token requests

Status: implemented in unreleased working tree; release verification incomplete.

Cold token calls must identify the same contract as the transaction target,
carry zero native currency, and use canonical ABI address words. The signer
cannot safely show a simple token transfer or approval when native value is
also sent, so combined-value calls are rejected. Unknown token amounts are
shown as base units because their decimals cannot be trusted from an incoming
request. A transfer-from review includes both token owner and recipient.

This limits compatibility with combined-value or nonstandard contract calls.
The restrictions do not prove that any contract behaves as its selector
suggests. A future richer review flow would need to present and bind every
value and obtain independent security review before changing this policy.
