
# raindash

A 24-hour rain forecast chart for a jailbroken Kindle Touch, for leaving on a window sill.

<img width="534" height="454" alt="Screenshot 2026-11-09 101646" src="https://github.com/user-attachments/assets/8918add0-b330-468b-a9c2-2ad9ffe65894" />

![preview](preview.png)

A server renders the chart as a PNG every 10 minutes, with a plain-English headline ("Just spitting, dry by 15:00") and a large "feels like" temperature. The Kindle downloads it over plain HTTP and draws it on the screen.
Rendering on the server keeps the Kindle side to a few lines of shell, and gets round the Kindle's outdated TLS
(it can't fetch modern HTTPS).

Forecast data: [Open-Meteo](https://open-meteo.com) (UK Met Office UKV model), CC BY 4.0.

## Server (any Linux box with Python 3)

```sh
apt install -y python3-pil fonts-dejavu-core nginx
python3 server/render.py /var/www/raindash        # writes rain-<location>.png
```

Run it from cron every 10 minutes (`server/raindash.cron`) and serve the folder over HTTP (`server/raindash.nginx`).
Use `--demo` to render made-up data.

Locations go in `server/locations.json` (copy `locations.example.json`). This file is gitignored, so precise
coordinates stay off GitHub. One location is marked `"kindle"`, and that one is also written as `kindle.png`.

Each time the Kindle fetches `kindle.png`, it adds its battery level to the request.
nginx logs these requests to `/var/log/raindash/heartbeat.log`, which shows whether the Kindle is alive.
The next render draws the battery level on the chart, with a warning below 20%.

The same script writes `kindle.sleep`: how many seconds a Kindle on battery should sleep before its next update.
The default is every 30 minutes from 06:00 to 22:00, and nothing overnight. Change it with `kindle_every` and
`kindle_hours` in `locations.json`; the Kindle picks it up at its next update.

Rotation and the y-axis scale are set at the top of `render.py`.

## Kindle (Kindle Touch, jailbroken, with KUAL)

1. Download the zip from [Releases](https://github.com/amiablealex/raindash-kindle/releases), unzip it, and set
   `IMAGE_URL` in `raindash/config.sh` (normally `http://<server>/kindle.png`).
2. Copy the `raindash` folder into `extensions/` on the Kindle.
3. KUAL → Rain Dash → **Start dashboard**. Use **Stop dashboard** to stop it.

**On battery** it sleeps between updates, with Wi-Fi off. Touch doesn't work while it's asleep. Press the power
button once to wake it: it refreshes the chart and stays awake for 2 minutes, long enough to press Home and open KUAL.
At 5% it shows "Please charge me" and stops updating until it's plugged in.
**On a cable** it stays awake and refreshes every `REFRESH_MIN` minutes (in `config.sh`).

`log.txt` in the extension folder records every update and sleep, with the battery charge before and after.
Tested on a Kindle Touch (B011) with firmware 5.3.7.3.
There it used about 4% of the battery a day, so expect roughly three weeks per charge from a battery in fair condition.

The scripts must have LF line endings. `.gitattributes` handles this when you clone with git.
