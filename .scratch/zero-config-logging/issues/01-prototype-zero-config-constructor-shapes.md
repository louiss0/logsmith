# Prototype zero-config constructor shapes

Type: prototype
Status: claimed
Blocked by: none

## Question

Prototype the smallest Dart constructor surface that makes `Logger.singleLine()` emit static themed terminal output while preserving explicit handler injection and a self-documenting `Logger.silent` escape. Compare concrete approaches for representing omitted handlers versus deliberate silence — nullable handler lists, constructor separation, sentinel-like techniques available in Dart, or explicit opt-out parameters — with compile-time and call-site consequences shown as small code excerpts.
