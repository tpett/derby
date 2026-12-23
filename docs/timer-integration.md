# Timer integration

The track and its timer are unknown until shortly before the event. It is expected to use a simple serial protocol over USB, but that is not confirmed. Everything else must work without it.

## Adapter

```swift
protocol TimerAdapter: Sendable {
    var events: AsyncStream<TimerEvent> { get }
    func connect() async throws
    func disconnect() async
    func arm(lanes: Set<Int>) async throws   // lanes that hold a car
    func reset() async throws
    func forceEnd() async throws             // no-op if unsupported
}

enum TimerEvent: Sendable {
    case connected(model: String?)
    case disconnected(reason: String?)
    case gateOpened                          // not all timers report this
    case result([Int: Int])                  // sensor number: microseconds
    case raw(direction: Direction, bytes: Data)
}
```

Only the driver knows the protocol. The engine maps sensors to lanes, using the mapping in Timer & Display.

| Implementation | Purpose |
|---|---|
| Simulator | Times near 3 seconds with jitter. Settings for a missing lane, no result, a disconnect, and a fixed seed for tests. |
| Serial driver | The real track |

Manual entry is not an adapter. The operator can type times on Race Control at any point, with or without a timer.

## Behavior

- Results arrive unprompted after the gate opens.
- A result for a heat that is not Armed or Running is logged and shown as a warning. It is never applied.
- A missing lane arrives blank for the operator to fill, mark DNF or re-run. A time in an empty lane is flagged.
- With no result 30 seconds after the gate opens (or after arming, if the timer does not report the gate), offer: keep waiting, enter by hand, or re-run. The timeout is adjustable.
- If a second result arrives before accept, keep the first and show a warning. Many timers resend.
- On disconnect, show it on Race Control and retry every 2 seconds. Do not change the heat.
- Some timers report place without time, or 0.000 or 9.999 for a missing lane. Treat those values as no time, per driver.
- Log every byte in both directions.

## Working out the protocol

1. Read the make and model from the timer. Look for a manual or published protocol.
2. Check [DerbyNet](https://github.com/jeffpiazza/derbynet), an open-source race manager with drivers for many timers. Read its license before copying code.
3. Plug it in and look for a new `/dev/cu.*` device. Some USB serial chips need a driver.
4. If there is no serial device, the timer may be HID or need its own software. Use manual entry for the event and revisit later.
5. Open the raw log. Try 9600 baud first, then 19200, 38400, 57600 and 115200. Garbled text means the wrong rate.
6. Record: power on, reset, a full heat, a heat with one lane empty, a heat where a car does not finish, and two heats in a row.
7. Save the logs as test fixtures and write the parser against them.
8. Add what you learned to this document.

Set aside at least two hours with the track before the event.
