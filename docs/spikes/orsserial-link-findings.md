# ORSSerialPort link findings (superseded)

**Superseded.** The production link is `PosixSerialLink` (termios, a dedicated read thread, an exclusive open), not ORSSerialPort, which cannot open a pty and so could not be tested end to end without hardware. The requirements below still describe what the link must guarantee; the pty tests in `Tests/DerbyTimerTests/Serial/PosixSerialLinkTests.swift` cover each one that a pty can show.

ORSSerialPort 2.1.0, from reading `ORSSerialPort.m`. Nothing here was run against a real device (M0.3b). Slice 4.3 ships `SerialLink`, `SerialLinkEvent` and `SerialTimerAdapter` against a fake link; the production link over `ORSSerialPort` does not exist yet.

## Library facts

- `reallyClosePort` sets the file descriptor to 0 before it delivers `serialPortWasClosed:` on the main thread. `isOpen` is therefore false before the callback arrives.
- A failed system `close()` reports a POSIX error through `didEncounterError` and returns without `serialPortWasClosed:`. The port may still be open.
- Errors from `setPortOptions` and `updateModemLines` arrive before `serialPortWasOpened:` and do not mean the open failed.
- `open()` queues the opened callback before it creates the read source. A `close()` made from the opened callback can race `open()`.
- Removal runs `cleanupAfterSystemRemoval`, which delivers `serialPortWasRemovedFromSystem:` and then calls `close`, which ends in `serialPortWasClosed:`. `ORSSerialPortsWereDisconnected` is posted separately.
- Delegate callbacks are delivered with `performSelectorOnMainThread:waitUntilDone:YES`, so `open()` can block on the main thread.
- There is no automatic reconnection.
- On a pty, `ORSSerialPort(path:)` returns nil, and unplug is not reported (see `m0-3a-serial.md`).

## Requirements for the production link

- Serialise open, close and every delegate callback on one executor, without holding a lock across `port.open()` or `port.close()`.
- Preserve event publication order.
- Emit `.closed` only from the close callback for the current open, never from `isOpen`; synthesize it only when no callback is pending (a port that never opened or an open that failed).
- Consume the original close callback exactly once before a reopen, so a late callback cannot reach the next connection as `.removed`.
- Report a failed close as `.closeFailed(code:)`, distinguished from other errors by the operation in progress, not by errno alone.
- Do not treat errors that arrive before `serialPortWasOpened:` as an open failure.
- Test a callback delivered before `open()` returns, and a close issued from the opened callback.
- Verify each ordering on real hardware.
