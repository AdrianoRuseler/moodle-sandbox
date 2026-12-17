# moodle-sandbox

Private code-execution services for a Docker-based Moodle:

| Service | Image | Used by | Address inside the sandbox network |
|---|---|---|---|
| `maxima` | [`mathinstitut/goemaxima`](https://github.com/mathinstitut/goemaxima) | STACK question type | `http://maxima:8080/goemaxima` |
| `jobe` | [`trampgeek/jobeinabox`](https://github.com/trampgeek/jobeinabox) | CodeRunner question type | `jobe` (port 80) |

Only the Moodle **server** talks to these services. Students' browsers never connect to them, so they need **no public URL, no reverse proxy and no TLS certificate**.

```text
moodle-app / moodle-cron ──(moodle-sandbox: internal Docker network)──► maxima:8080   (STACK)
                                                                      └─► jobe:80       (CodeRunner)
```

## Security model

- **No published ports.** Nothing listens on the host.
- **Internal network.** `moodle-sandbox` is created with `docker network create --internal`. It has no route to the internet, the host, or other Docker networks, so student code running in Jobe cannot reach BigBlueButton, databases, the LAN or the internet.
- **Only Moodle can call it.** The Moodle web and cron containers join this network in addition to their own.
- **Least privilege for Maxima.** The container is read-only, uses a tmpfs for `/tmp`, and has only the `SETUID` and `SETGID` capabilities.
- **Resource caps for Jobe** (`JOBE_CPUS`, `JOBE_MEMORY`), so runaway student programs cannot starve the rest of the server.
- **Moodle's cURL protection stays on.** The blocked-hosts list keeps every private range blocked except the sandbox subnet.

## Repository layout

```text
moodle-sandbox/
├── compose.yaml                        # services (official images)
├── compose.local.yaml                  # override: locally built images
├── .env.example                        # settings template -> copy to .env
├── scripts/
│   ├── create-network.sh               # create the internal network (idempotent)
│   ├── build-local.sh                  # build images from upstream sources
│   ├── update.sh                       # pull or build, restart, prune, test
│   ├── test.sh                         # smoke tests (+ --full Jobe test suite)
│   ├── moodle-curl-blocklist.py        # generate Moodle cURL blocked hosts list
│   └── lib.sh                          # shared helpers
├── moodle/
│   ├── docker-compose.moodle-snippet.yml  # lines to add to the Moodle project
│   └── configure-moodle.sh             # apply Moodle settings via admin CLI
└── secrets/
    └── api_keys.example                # optional Jobe API keys (local build)
```

## Requirements

- Linux host with Docker Engine and the Docker Compose plugin
- `git` and `python3` (for local builds and the helper scripts)
- A Docker-based Moodle whose web and cron containers can join an external network
- Moodle plugins installed: **STACK** (`qtype_stack`) and/or **CodeRunner** (`qtype_coderunner`)

## Quick start

```bash
git clone https://github.com/AdrianoRuseler/moodle-sandbox.git /opt/moodle-sandbox
cd /opt/moodle-sandbox
cp .env.example .env
nano .env                         # set STACKMAXIMA_VERSION (see below)

chmod +x scripts/*.sh moodle/*.sh
scripts/create-network.sh
docker compose up -d
scripts/test.sh
```

### Choosing `STACKMAXIMA_VERSION`

The goemaxima image tag is the **stackmaxima** version. That's a date-like number (e.g. `2026111800`), not the STACK or Maxima version.

1. In Moodle, go to *Site administration → Plugins → Plugins overview* and note the `qtype_stack` version.
2. Find the matching row in the table in the [goemaxima README](https://github.com/mathinstitut/goemaxima).
3. Put the stackmaxima version in `.env` and note the **Maxima version** from the same row, which you'll need in the STACK settings.

When you upgrade STACK, update `STACKMAXIMA_VERSION` and run `scripts/update.sh`.

### Subnet

The default subnet is `172.31.250.0/24`. Before creating the network, check that nothing else uses it:

```bash
docker network ls
ip route | grep 172.31.250
```

If you change `SANDBOX_SUBNET`, regenerate Moodle's cURL blocked-hosts list (see below).

## Connecting Moodle

### 1. Attach the Moodle containers to the sandbox network

In your **Moodle** project's `docker-compose.yml`, add the lines from [`moodle/docker-compose.moodle-snippet.yml`](moodle/docker-compose.moodle-snippet.yml):

```yaml
services:
  moodle:
    networks: [default, sandbox]
  moodle-cron:
    networks: [default, sandbox]

networks:
  sandbox:
    external: true
    name: moodle-sandbox
```

Then, from the Moodle project folder:

```bash
docker compose up -d --no-deps moodle moodle-cron
docker exec moodle-app php -r 'echo file_get_contents("http://jobe/jobe/index.php/restapi/languages"),"\n";'
```

### 2. Allow Moodle's cURL to reach the sandbox

By default, Moodle blocks requests to private addresses, including `172.16.0.0/12`. Generate a list that keeps every private range blocked **except** the sandbox subnet:

```bash
python3 scripts/moodle-curl-blocklist.py
```

With the default subnet, `172.16.0.0/12` is replaced by:

```text
172.16.0.0/13
172.24.0.0/14
172.28.0.0/15
172.30.0.0/16
172.31.0.0/17
172.31.128.0/18
172.31.192.0/19
172.31.224.0/20
172.31.240.0/21
172.31.248.0/23
172.31.251.0/24
172.31.252.0/22
```

Apply the settings in one of two ways:

- **Automatically:** `moodle/configure-moodle.sh moodle-app /var/www/html`. This reads the current list, carves out the sandbox subnet, adds ports 80 and 8080, and sets the STACK and CodeRunner server addresses.
- **By hand:** *Site administration → General → Security → HTTP security*:
  - **cURL blocked hosts list:** paste the output of the script.
  - **cURL allowed ports:** make sure `80` and `8080` are listed.

### 3. Plugin settings

**STACK** (*Site administration → Plugins → Question types → STACK*):

| Setting | Value |
|---|---|
| Platform type | `Server` |
| Maxima version | from the goemaxima table row you chose |
| URL of the remote Maxima server | `http://maxima:8080/goemaxima` |

Then open the STACK **healthcheck** page. All checks should pass, including rendered plots.

**CodeRunner** (*Site administration → Plugins → Question types → CodeRunner*):

| Setting | Value |
|---|---|
| Jobe server | `jobe` (no `http://`, no port) |
| Jobe API key | anything, unless you built Jobe with API keys |

Then preview one of CodeRunner's sample questions.

`configure-moodle.sh` sets the STACK platform and URL and the CodeRunner Jobe server for you. Choose the STACK Maxima version in the admin page, and check all values there once.

## Image modes: official or locally built

### Official images (default)

```ini
COMPOSE_FILE=compose.yaml
```

`scripts/update.sh` pulls the newest images from Docker Hub. You get security fixes only when the upstream maintainers publish new images.

### Locally built images (fresh security fixes)

```ini
COMPOSE_FILE=compose.yaml:compose.local.yaml
```

`scripts/build-local.sh` builds both images on this server from the upstream sources:

| Image | Built from | How |
|---|---|---|
| `local/jobeinabox:latest` | `JOBE_GIT` (`JOBE_REF`) | `docker build --pull --no-cache`, so the base OS and packages are always fresh. `TZ` comes from `.env`. |
| `local/goemaxima:${STACKMAXIMA_VERSION}` | `GOEMAXIMA_GIT` (`GOEMAXIMA_REF`) | clones or updates `build/goemaxima`, pulls the Dockerfile's base images, runs the upstream `buildimage.sh ${STACKMAXIMA_VERSION}`, and retags `goemaxima:<version>-dev`. |

Leave `JOBE_REF` and `GOEMAXIMA_REF` empty to build each repository's default branch, or pin a branch, tag or commit.

```bash
scripts/build-local.sh            # both
scripts/build-local.sh jobe       # only Jobe
scripts/build-local.sh maxima     # only goemaxima
docker compose up -d
scripts/test.sh
```

The goemaxima build compiles Maxima and takes a while. Make sure the version you set is listed in `build/goemaxima/versions`.

### Optional: Jobe API keys (local build only)

Jobe accepts API keys when they're baked in at build time:

```bash
cp secrets/api_keys.example secrets/api_keys
nano secrets/api_keys        # one line per key:  'YOUR-KEY' => 60,   (key => max requests per hour; 0 = unlimited)
scripts/build-local.sh jobe
docker compose up -d jobe
```

Then set the same key in CodeRunner's **Jobe API key** setting. `secrets/api_keys` is git-ignored. Because Jobe is only reachable from the internal network, API keys are optional.

## Updating

```bash
scripts/update.sh             # pull (official) or rebuild (local), restart, prune, test
scripts/update.sh --no-test
```

To update automatically, for example every Sunday at 04:17, add this to `/etc/cron.d/moodle-sandbox`:

```cron
17 4 * * 0  root  /opt/moodle-sandbox/scripts/update.sh >> /var/log/moodle-sandbox-update.log 2>&1
```

Avoid running updates during exams. Containers are recreated, so running STACK or CodeRunner checks fail for a few seconds.

## Testing

```bash
scripts/test.sh          # languages, a Python run, Maxima /metrics, isolation checks
scripts/test.sh --full   # also Jobe's own test suite (several minutes)
```

The tests run from a temporary `curlimages/curl` container on the sandbox network, which is the same view Moodle has. They also check that Jobe **cannot** reach the internet and that the network is internal.

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| STACK healthcheck or CodeRunner reports a blocked URL | Moodle cURL security | Section *Allow Moodle's cURL to reach the sandbox* |
| `Could not resolve host: jobe` / `maxima` from Moodle | Moodle container not on the sandbox network | Add the network snippet, then `docker compose up -d --no-deps moodle moodle-cron` |
| `network moodle-sandbox declared as external, but could not be found` | Network not created yet | `scripts/create-network.sh` |
| STACK healthcheck: version mismatch | `STACKMAXIMA_VERSION` doesn't match `qtype_stack` | Pick the right row in the goemaxima table, run `scripts/update.sh` |
| `pull access denied for local/...` | Local mode enabled but images not built | `scripts/build-local.sh`, or switch `COMPOSE_FILE` back to `compose.yaml` |
| goemaxima build fails | Version not in `build/goemaxima/versions`, or upstream build changed | Check `STACKMAXIMA_VERSION` and pin `GOEMAXIMA_REF` to a working tag |
| Server slow during programming exams | Jobe using too many resources | Lower `JOBE_CPUS` or `JOBE_MEMORY`, or move the sandbox to its own server |

Useful commands:

```bash
docker compose ps
docker compose logs -f jobe
docker compose logs -f maxima
docker stats maxima jobe
docker network inspect moodle-sandbox
```

## Removing

```bash
docker compose down
docker network rm moodle-sandbox     # after detaching Moodle from it
```

Then remove the network lines from the Moodle compose file and restore Moodle's cURL blocked-hosts list.

## Credits

- [goemaxima](https://github.com/mathinstitut/goemaxima) by mathinstitut
- [jobeinabox](https://github.com/trampgeek/jobeinabox) and [Jobe](https://github.com/trampgeek/jobe) by Richard Lobb
- [STACK](https://stack-assessment.org/) and [CodeRunner](https://coderunner.org.nz/) question types for Moodle

Check each upstream project's license before redistributing built images.
