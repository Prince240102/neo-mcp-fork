# Neo server-only profile spike

Runs our own claw-server beside the installed BrowserOS neo and checks whether agents can
choose between saved profiles. Result: **pass** with a one-function server fork
([`../patches/0001-server-only-profile-choice.patch`](../patches/0001-server-only-profile-choice.patch)), and also with the stock server under
`BROWSERCLAW_HOSTED_MODE=1`. Only throwaway state in `/tmp/neo-spike` is used.

Tested: BrowserOS neo 0.52.1.2 (Chromium 155.0.8319.26, Linux .deb), claw-server 0.0.104
built from BrowserOS `016c897`.

```sh
# build (packages/browseros-agent): cargo build -p claw-server --release
#   -> target/release/browseros-claw-server-rs; copy to /tmp/neo-spike/bin/claw-server-{baseline,fork}
python3 -I cookie-server.py 8799 &   # local probe page
./seed-profiles.sh                   # Default + "Spike Alpha" + "Spike Beta", one cookie each
./launch-neo.sh &                    # installed Neo, headless, CDP 9333, bundled server off
./run-server.sh /tmp/neo-spike/bin/claw-server-baseline 9433 baseline &
bun probe.ts http://127.0.0.1:9433/mcp    # step 2: Free withholds the profile tools
./run-server.sh /tmp/neo-spike/bin/claw-server-fork 9434 fork &
bun pair.ts http://127.0.0.1:9434/mcp     # step 3: two concurrent agents + Default control
```
