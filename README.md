# Tiriko — smart water system

Meters every station's water, sells jerricans and truck loads by M-Pesa, bills
connected buildings, and controls valves, following the specification in
[docs/](docs/). Live at **https://tiriko.goramaber.com**.

| Part | Where | Technology |
|---|---|---|
| Backend, REST API, M-Pesa callbacks, device handling | [backend/](backend/) | Elixir, Phoenix 1.8, Oban, Tortoise311 |
| Web back office (setup, reports, exports) | [backend/lib/tiriko_web/live/admin/](backend/lib/tiriko_web/live/admin/) | Phoenix LiveView |
| Mobile app (owner, attendant, customer) | [mobile/](mobile/) | Flutter |
| Database | — | PostgreSQL 16 + TimescaleDB |
| Device link | [infra/mosquitto/](infra/mosquitto/) | Mosquitto MQTT, TLS on port 8883 |
| Deployment | [infra/docker-compose.prod.yml](infra/docker-compose.prod.yml) | Docker Compose behind the shared nginx |

No Elixir or Flutter install is needed: [bin/mix](bin/mix) and [bin/flutter](bin/flutter) run them in Docker.

## Development

```sh
docker network create tiriko-dev
docker build -t tiriko-elixir-dev -f infra/dev.Dockerfile infra
docker compose -f infra/docker-compose.dev.yml up -d           # TimescaleDB + Mosquitto

cd backend
../bin/mix deps.get
../bin/mix ecto.setup
ADMIN_EMAIL=admin@tiriko.local ADMIN_PASSWORD=dev-password-123 DEMO=true ../bin/mix run priv/repo/seeds.exs
PORT_MAP=127.0.0.1:4000:4000 ../bin/mix phx.server            # http://localhost:4000/admin
../bin/mix tiriko.simulate                                     # fake controllers (separate terminal)
MIX_ENV=test ../bin/mix test
```

`DEMO=true` creates the network from the device list: the main station
(borehole DN80 meter, a jerrican tap, a truck point), and Stations A and B (inlet
meter, a jerrican tap, a truck point, 2 buildings each — one postpaid, one
prepaid). Its prices are placeholders.

The simulator acts as the three UC300 controllers: it publishes readings every
few seconds and confirms valve commands, so everything can be tried before the
hardware is installed.

Mobile app:

```sh
cd mobile
../bin/flutter analyze && ../bin/flutter test
../bin/flutter build apk --release                             # build/app/outputs/flutter-apk/app-release.apk
# Against a local server: --dart-define=API_URL=http://10.0.2.2:4000
```

## How the parts talk

**Controllers → platform (MQTT).** Each UC300 logs in to the broker with its
controller ID as username and may only use its own topics
([acl](infra/mosquitto/acl)):

```
tiriko/<controller_id>/up     {"ts": 1764680000, "readings": {"ch1": 123456.7}, "valves": {"ch3": "open"},
                               "ack": {"id": "<command id>", "result": "ok"}}
tiriko/<controller_id>/down   {"id": "<command id>", "action": "open"|"close", "channel": "ch3", "litres": 20}
```

Readings are cumulative litres per meter channel. Buffered readings sent after
a 4G outage keep their own `ts`. The whole wire format is in
[protocol.ex](backend/lib/tiriko/devices/protocol.ex), so matching the exact
UC300 configuration is a change in that one file.

Add a controller's broker login:

```sh
docker run --rm -v "$PWD/infra/mosquitto":/m eclipse-mosquitto:2 mosquitto_passwd -b /m/passwd <controller_id> <password>
docker compose -f infra/docker-compose.prod.yml --env-file infra/.env.prod restart mqtt
```

**Station processes.** One Elixir process per controller stores readings,
charges prepaid buildings for water used, watches for night flow, and closes
the supply when prepaid credit runs out. Every valve command is logged and
must be confirmed by the controller; if it isn't, it is resent up to three
times, then raises a "valve did not move" alert.

**M-Pesa (Daraja).** Paybill payments arrive at
`/api/mpesa/c2b/confirmation/<MPESA_CALLBACK_SECRET>`. The account number
typed is matched to a building; anything else goes to the unmatched list for
the owner. An M-Pesa code is never credited twice. Money is applied to the
oldest unpaid bills first; any extra stays as credit.

**Scheduled jobs (Oban).** Every 5 min: controller-offline and borehole checks.
Daily: late penalties, overdue warnings and shut-offs, loss check. 1st of the
month: building bills, sent by SMS.

## Production

```sh
docker compose -f infra/docker-compose.prod.yml --env-file infra/.env.prod up -d --build
docker exec -e MQTT_ENABLED=false tiriko-app /app/bin/seed     # first admin, once
```

- Secrets: `infra/.env.prod` (not in git).
- Web: the shared nginx in `/home/Production/mxroute-app` proxies
  tiriko.goramaber.com to the `tiriko-app` container
  (`nginx/conf.d/tiriko.conf`). The certificate is renewed by that project's
  certbot.
- Backups: one database dump per day in `infra/backups/`. They are not
  copied off the server or pruned yet.

## Status

Built and tested:
- **Phase 1:** device link, readings, dashboard, stations, buildings,
  tariffs, monthly bills, M-Pesa Paybill payments, SMS, back office, owner app.
- **Phase 2, partly:** prepaid credit, automatic supply-control rules, valve
  commands with confirmation and retries, alerts, two-level water balance,
  attendant view of their station.
- **Phase 3, partly:** customer app login (own building), WRA abstraction
  figures, Excel exports of payments and bills.

Not done yet:
- **Jerrican/truck pay-then-dispense** (Phase 2): STK push and the
  attendant's *Sell water* screen. The Daraja STK client, the sales table and
  the "close after N litres" command exist; the sale flow still has to be
  wired together.
- **Push notifications** through Firebase: new alerts reach the open app
  live and go to owner phones by SMS. FCM needs a Firebase project.
- **WhatsApp bills with PDF** (Phase 3).
- **M-Pesa credentials** in `infra/.env.prod`. Until they are set, Paybill
  payments are not received. SMS (Gora) and email (MXroute SMTP) are set.
- After a certificate renewal, restart `mqtt` so it loads the new certificate.
