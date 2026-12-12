# pterodactyl-v2-installer

Free installer for **Pterodactyl Panel 2.0** (`2.0-develop`) plus Wings on Ubuntu, with an interactive menu for installation and panel configuration (domain/IP, DNS check and Let's Encrypt SSL).

Created by **Milan** from [VirtCloud.net](https://virtcloud.net). Free for personal, non-commercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE).

> Pterodactyl 2.0 is a pre-release/development branch. Set up a domain and HTTPS before using it as a public, customer-facing panel.

## Supported systems

- Ubuntu 22.04 LTS
- Ubuntu 24.04 LTS

## Usage

Run as root from a terminal. The script runs straight from GitHub; nothing is saved on the server:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/VirtCloud-net/pterodactyl-v2-installer/main/pterodactyl-v2-installer.sh)
```

The installer opens a menu. Use the arrow keys to choose and Enter to confirm:

| Option | What it does |
| ------ | ------------ |
| Install Pterodactyl v2 | Full install on a fresh server. Optionally asks for the panel domain/IP and SSL first and applies them at the end of the installation. |
| Update Pterodactyl v2 | Updates an existing panel to the latest `2.0-develop` commit and Wings to the latest release. Backs up the panel files and database first. |
| Configure existing panel | Changes the address of an existing panel: domain or IP, DNS check, Let's Encrypt SSL and HTTP → HTTPS redirect. |

The output stays minimal: one line per step, health checks only show problems, and a short summary at the end. Full command output goes to `/var/log/pterodactyl-v2-installer.log`. To see what the installer is doing, run this in a second SSH session:

```bash
tail -f /var/log/pterodactyl-v2-installer.log
```

Each run starts a fresh log. The logs of the previous 3 runs are kept as `.log.1` (newest) to `.log.3`.

## Installation

Installs on a fresh server only; it stops if a panel already exists in `/var/www/pterodactyl`.

- Pterodactyl Panel 2.0 with PHP 8.4, MariaDB 11.8 LTS, Redis (official repository, latest), NGINX, Composer (latest) and Node.js 24 LTS
- Docker and Wings
- A default admin user
- A `VirtCloud.net` location with node `node01` and its Wings configuration
- Node disk space: 90% of the free disk space (10% stays free for the system)
- Maximum web upload file size of 250 MB (node, NGINX and PHP)
- 50 allocations on `0.0.0.0` (ports `25565`–`25614`), shown in the panel with the server IP as alias
- A local database host for game server databases

All generated credentials are saved to `/root/pterodactyl_credentials.txt`.

## Update

Updates a panel in `/var/www/pterodactyl`, also one that this installer did not install.

1. Backs up the panel files (without `vendor` and `node_modules`) and the database to `/var/backups/pterodactyl/<timestamp>/`.
2. Puts the panel in maintenance mode.
3. Upgrades the stack: PHP to 8.4 (NGINX is switched to the new PHP-FPM socket), MariaDB to 11.8 LTS, Node.js to 24 LTS, plus the latest NGINX, Redis and Composer. Changed config files are kept.
4. Downloads the latest `2.0-develop` commit, then runs `composer install`, builds the frontend and runs the migrations.
5. Fixes file permissions, restarts PHP-FPM, NGINX and the queue worker, and turns maintenance mode off.
6. Updates Wings to the latest release when Wings is installed. The old binary is kept in the backup folder.

Parts that are already on the latest version are skipped: no reinstall and no service restart. The panel build is skipped when the panel is already on the latest commit.

If a panel step fails, the panel stays in maintenance mode and the installer shows where the backup is. If only the Wings update fails, the panel is already updated and online, and the old Wings binary keeps running.

After a successful update (all health checks pass), only the 3 newest backups are kept and older ones are removed. The backup of the update that just ran is always kept, so you can still roll back if a problem shows up later.

## Domain, DNS and SSL

With a domain such as `example.com`, the installer uses:

| Record | Points to |
| ------ | --------- |
| `panel.example.com` | Public IP of the server (A record) |
| `node01.example.com` | Public IP of the server (A record) |

It shows the required records and checks them automatically (via 1.1.1.1, falling back to the server's resolver). SSL can only be chosen once both records point to this server, DNS is checked again right before the certificate is requested, and Let's Encrypt is never used for an IP address. Valid existing certificates are reused.

With SSL, NGINX serves the panel over HTTPS and redirects HTTP to HTTPS, Wings uses the `node01` certificate, and certificates renew automatically.

Applying a domain/IP is transactional. The installer backs up every file it changes (`*.bak-installer-<timestamp>`): the NGINX site, `.env` and the Wings config. If a step fails or is interrupted, it restores those files and the node settings and reloads NGINX and Wings.

- **New installation:** if DNS or Let's Encrypt fails, the installation finishes on HTTP with a clear warning.
- **Existing panel:** if SSL was requested but cannot be set up, nothing is changed.

## Environment variables

Optional:

| Variable           | Default                 |
| ------------------ | ----------------------- |
| `ADMIN_EMAIL`      | `changethis@email.com`  |
| `ADMIN_FIRST_NAME` | `Admin`                 |
| `ADMIN_LAST_NAME`  | `Admin`                 |
| `APP_TIMEZONE`     | `Europe/Amsterdam`      |
| `SERVER_IP`        | Auto-detected IPv4      |
| `PUBLIC_IP`        | Auto-detected public IPv4 (used for the DNS check) |

Set `SERVER_IP` to the public IP when the server sits behind NAT. The panel, Wings and the database host all use this address.

Example:

```bash
ADMIN_EMAIL=admin@example.com bash <(curl -fsSL https://raw.githubusercontent.com/VirtCloud-net/pterodactyl-v2-installer/main/pterodactyl-v2-installer.sh)
```

## Ports

- TCP `80` (Panel) and `443` (Panel, with SSL)
- TCP `8080` (Wings)
- TCP `2022` (SFTP)
- TCP `3306` (MariaDB, game server databases)
- TCP + UDP `25565`–`25614` (game server allocations)

Before installing, the script checks that these ports are free. If UFW, firewalld or a restrictive iptables policy is active, it opens them for every network. Ports in an external or provider firewall must still be opened by hand.

## Contributing

Issues and pull requests are welcome.

## Credits

Created by Milan from [VirtCloud.net](https://virtcloud.net). Not affiliated with the Pterodactyl project.

## License

[PolyForm Noncommercial License 1.0.0](LICENSE). Copyright (c) 2026 Milan - VirtCloud.net.

- **Allowed:** personal use, hobby projects, learning and testing, and changing and sharing the installer, as long as nobody makes money from it.
- **Not allowed:** use by companies or for any commercial purpose, such as hosting providers installing panels for paying customers, or selling or reselling the installer or services built on it.
- Anyone who shares the installer, changed or not, must include the [LICENSE](LICENSE) and the `Required Notice` line with the credit to Milan - VirtCloud.net.

For commercial use, contact [VirtCloud.net](https://virtcloud.net).
