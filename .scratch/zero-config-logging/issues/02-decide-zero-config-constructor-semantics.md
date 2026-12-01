# Decide zero-config constructor semantics

Type: grilling
Status: claimed
Blocked by: 01

## Question

Decide the exact constructor semantics for zero-config logging: what omitted handlers mean, what explicit empty handler lists mean after the behavior correction, how `Logger.silent` is shaped across the three logger kinds, whether `defaultLogger` becomes an ordinary zero-config logger, and what migration note v1.1 must state.
