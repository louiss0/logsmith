# Decide convenience lowering and conflict rules

Type: grilling
Status: open
Blocked by: 02, 03

## Question

Decide how the Logger-level format convenience lowers into the existing Handler pipeline: whether it is exactly one implicit default handler, what happens when format convenience and explicit handlers are supplied together, whether advanced users can mix them, whether Handler also gains named constructors for built-in formats, and how the custom `String Function(Record)` seam remains visible without being mandatory.
