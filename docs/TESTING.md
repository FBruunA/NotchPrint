# Testing

## Harness

`swift run -c release StressTest --mock-script Tools/mock_printer.py [--real http://<ip>] [--smoke|--quick|--full]`

`Tools/mock_printer.py` is a small Python server that imitates a Moonraker printer (a simulated job that cycles through printing, paused, complete and idle, plus a 30 fps multipart camera stream). It can misbehave on purpose:

- camera stream (`?chaos=`): `die`, `stall`, `garbage`, `nolength`, `drip`, `truncate`, `badjpeg`, `http500`, `slowstart`
- JSON endpoints (`/__chaos?mode=`): `500`, `timeout`, `badjson`, `empty`, `partialjson`
- `/__stats` reports open connections so leaks can be detected

## Suites

- **smoke (default, about 10-20 s):** parser fuzz, one outage-and-recovery case, and with `--real` a read-only check of a real printer (frame rate, parse errors, cold-connect time to first frame).
- **quick / full:** parser fuzz (thousands of randomised streams), every chaos mode, repeated outages, a camera-switch storm (no leaked connections, no stale frame from the other camera), client churn, a soak with random chaos, and a longer real-printer run.

The tests that touch a real printer only send read-only `GET` requests.

## Results (Snapmaker U1, one MacBook)

| Check | Result |
|---|---|
| Smoke suite | 13 of 13 passed |
| Warm camera, 5 s | 30.2 fps, max gap 130 ms, 0 parse errors, 0 reconnects |
| Cold connect to first frame | p50 60 ms, p95 68 ms (3 connects) |
| Outage recovery (mock) | client 0.29 s, monitor 1.19 s |
| Mock chaos suites (`--quick`) | 39 of 39 passed |
| Idle CPU (app collapsed) | about 2-3 % of one core |
| Hover to first drawn frame | p95 about 29 ms (100 hover cycles) |

## What the harness found

- `Content-Length` was never parsed because a split on `Character` doesn't split on CRLF, so the last frame was held back and lost.
- A frame whose boundary straddled the end of its declared length lost the next frame.
- A truncated or oversized `Content-Length` could swallow later frames.
- Streams without `Content-Length` produced no frames under `URLSession`'s native multipart handling.

All fixed. The bug that made the camera show "Connecting" forever (the client waited for boundaries that `URLSession` had already stripped) was found by pointing the client at the real printer, not by the mock suites, which is why the real-printer check is part of the smoke test.

## Not covered

Automated UI tests, other macOS versions and displays, and printers other than a Snapmaker U1.
