# Security

## Threat Model
- forged callback sender
- replayed callback payload
- duplicate slice execution
- stale order execution after completion
- reentrancy on execution path

## Mitigations
- callback sender check against callback proxy
- first callback argument ReactVM ID validation
- monotonic `sliceNonce`
- callback hash dedupe
- `nonReentrant` modifiers
- status, bounds, and expiry checks

## Residual Risks
- low heartbeat frequency in inactive pools
- destination execution adapter configuration risk
