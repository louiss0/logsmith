# 12: Implement AsyncLogger

**What to build:** AsyncLogger wraps any logger with bounded asynchronous delivery, drop-oldest backpressure, fatal draining, explicit flush and close lifecycle, and contained error reporting.

**Blocked by:** 11

**Status:** claimed
**Labels:** ready-for-agent

- [ ] Constructor validates positive capacity and preserves the inner logger name.
- [ ] Events are delivered in accepted order through a bounded queue off the logging call path.
- [ ] A full queue drops the oldest event and reports the drop through the async error path.
- [ ] Fatal records drain queued events synchronously before returning.
- [ ] flush drains all queued events and close drains then closes the inner logger where possible.
- [ ] Logging after close follows the specified lifecycle and error-reporting behavior.
- [ ] withAttrs preserves async capacity, inner delivery behavior, and persistent attrs.
