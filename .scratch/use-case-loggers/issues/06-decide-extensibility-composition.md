# Decide extensibility and composition without public handlers

Type: grilling
Status: open
Blocked by: 02

## Question

Decide how advanced users extend v2 logging once Handler is internal: whether they implement the shared `Logger` interface, use public formatting/sink utilities, compose loggers for fan-out, wrap loggers for async delivery, or use a documented custom-output escape hatch. Determine whether `Emitter`, `Record`, sinks, or stream policies remain public.
