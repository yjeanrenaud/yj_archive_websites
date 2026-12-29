# yj_archive_websites
static website copy in a docker, TLS enabled, with fully automated updates
This is a docu for me, maybe helpful for others, too
## Motivation and Features 
I needed to archive a [WordPress](https://www.wordpress.org) website.
Therefore, I use a VM with Ubuntu (Noble Numbat, 24.04.5 LTS) but any other systemd-employing linux flavour will likely do the trick.
The website is running purely on html, css and js. It is a really static, so we don't need a DB server or anything fancy that might open up additional attack vectors, too. The website is residing in `opt/WEBSITE/html` and mounted read-only to two dockers stacked running [Apache2](https://httpd.apache.org/) and [caddy server](https://github.com/caddyserver/caddy) as reverse proxy. By this, we do have TLS via [Let's Encrypt](https://letsencrypt.org/) and we expose only port 80 and 443. Caddy deploys Automatic HTTPS (via Let's Encrypt) as default when we do not specify our domain names explicitly with `http://`. BY this, there is nothing I needed to take care of.
The scripts are set up to check daily for updates, verify the new docker images to be running (using a simple curl) and if not, recover the old image.
unattended updates for the machine hosting the dockers are enabled, too. Hence, I don't need to do anything manually despite checking the logs frequently.

## Prerequisites
- [HTTrack](https://www.httrack.com/)
- Python 3
- a VM of some Linux flavour, [Docker](https://www.docker.com) already set up (or set it up in step 6)
## Steps
1. use [HTTrack](https://www.httrack.com/) to copy the front-end locally
2. adapt and use [local.py](local.py) to fix some issues with full paths in URLs etc
3. run it from your local folder, use F12 to check for dependencies, e.g. in `/wp-content/plugins/plugin-name/assets/js` etc, and copy them over, too. Do so until you get no errors anymore
4. sudo mkdir -p `/opt/WEBSITE/html`
5. copy the website to `/opt/WEBSITE/html`
6. copy [/opt/WEBSITE/health.txt](/opt/WEBSITE/health.txt) to `/opt/WEBSITE`.
7. adapt and deploy [docker-compose.yml](docker-compose.yml) to `/opt/website`, also [Caddyfile](Caddyfile) and [Dockerfile.txt](Dockerfile.txt)
8. if not already set up, install Docker, curl and unattended-upgrades (for Debian and Ubuntu)
```
apt update
apt install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin \
    unattended-upgrades \
    curl
```
7. fire up the docker `docker compose up -d` and test the archived website
8. copy and adapt the [update script](/usr/local/sbin/WEBSITE-update.sh) to `/usr/local/sbin/WEBSITE-update.sh`
9. copy and adapt the[ backup script](/usr/local/sbin/WEBSITE-backup.sh)  to `/usr/local/sbin/WEBSITE-backup.sh`
10. make them executable `chmod 700 /usr/local/sbin/WEBSITE-update.sh && chmod 700 /usr/local/sbin/WEBSITE-backup.sh`
11. copy [/etc/apt](/etc/apt) folders to `/etc/apt/` to make sure we have docker updates on the stable branch only
12. deploy [cleanup scripts](/etc/systemd) to `/etc/systemd` to make daily and weekly cleanups of unused images, set up logrotate
13. set it effective
```
systemctl daemon-reload
systemctl enable --now docker.service
systemctl enable --now WEBSITE-update.timer
systemctl enable --now WEBSITE-cleanup.timer
systemctl enable --now apt-daily.timer
systemctl enable --now apt-daily-upgrade.timer
systemctl restart systemd-journald
```
14. check with 
```
docker ps
systemctl --failed
systemctl list-timers --all
curl -I https://WEBSITE.COM
curl -I https://www.WEBSITE.COM
```



## Todos
- automate log reports, e.g. via e-mails

## License
It's all under [AGPL 3.0](LICENSE)
