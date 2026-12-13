# samba-ad-dc

Samba Active Directory Domain Controller als Docker-Image, gebaut aus dem
aktuellen stabilen Samba-Release (GPG-Signatur wird beim Build geprüft), mit
Unraid-Template.

*Samba AD DC container built from the latest stable Samba release, with an
Unraid template. Image: `ghcr.io/sysrix/samba-ad-dc`.*

- Image: `ghcr.io/sysrix/samba-ad-dc:latest` (zusätzlich Tags `4.25` und `4.25.3` usw.)
- Basis: Debian 12 (bookworm), Samba aus dem Quellcode
- Ein wöchentlicher GitHub-Actions-Lauf baut automatisch, sobald ein neues Samba-Release erscheint.
  Vor jedem Push legt ein Test eine Wegwerf-Domäne an und prüft LDAP, DNS und SMB.

## Betriebsarten

| `SAMBA_MODE` | Beim ersten Start |
|---|---|
| `join` (Standard) | Tritt einer bestehenden Domäne (Windows oder Samba) als zusätzlicher DC bei. Für die Migration weg von Windows-DCs. |
| `provision` | Legt eine neue Domäne an. |

Ab dem zweiten Start wird nur noch Samba mit der vorhandenen Konfiguration gestartet.
Die Passwort-Variablen danach aus der Container-Konfiguration löschen.

## Variablen

| Variable | Pflicht | Beschreibung |
|---|---|---|
| `REALM` | ja | Realm / DNS-Domäne in Großbuchstaben, z. B. `FIRMA.LOCAL` |
| `DOMAIN` | ja | NetBIOS-Domänenname, z. B. `FIRMA` |
| `SAMBA_MODE` | | `join` oder `provision` |
| `JOIN_USER` | | Domänen-Admin für den Beitritt (Standard `Administrator`) |
| `JOIN_PASSWORD` / `JOIN_PASSWORD_FILE` | bei `join` | Passwort des Beitritts-Kontos |
| `ADMIN_PASSWORD` / `ADMIN_PASSWORD_FILE` | bei `provision` | Administrator-Passwort der neuen Domäne |
| `DNS_FORWARDER` | | Upstream-DNS für Namen außerhalb der Domäne |
| `FUNCTIONAL_LEVEL` | | `ad dc functional level`, Standard `2016`. Muss mindestens der Ebene der bestehenden Domäne entsprechen. Ab 2012 stuft Samba das als experimentell ein. |
| `BASE_SCHEMA` | | Schema für neue Domänen, Standard `2019` |
| `SAMBA_DEBUG_LEVEL` | | Log-Level 0–10, Standard `1` |
| `HOST_IP` | | Eigene IP, falls die automatische Erkennung nicht passt |

## Voraussetzungen

- **Eigene, feste IP-Adresse** (Unraid: Netzwerk `br0`). Der Host-Netzwerkmodus geht auf Unraid nicht,
  weil Unraids eigenes Samba die Ports 139/445 belegt.
- **Fester Hostname**, höchstens 15 Zeichen: `--hostname=dc2`
- **`--cap-add=SYS_ADMIN`**: Samba speichert NT-ACLs in `security.*`-xattrs.
- **Volumes auf einem Dateisystem mit xattr-Unterstützung**. Auf Unraid
  `/mnt/cache/appdata/...` oder `/mnt/diskX/...` verwenden, **nicht** `/mnt/user/...`.
  Der Container prüft das beim Start und bricht mit einer Meldung ab, wenn es nicht passt.
- **Uhrzeit:** Der Host muss per NTP synchronisiert sein (Kerberos toleriert nur 5 Minuten Abweichung).
- **DNS beim Beitritt:** `--dns=<IP eines bestehenden DC>`. Nach der Migration auf die eigene IP umstellen.

## Installation auf Unraid

### Variante A: Template per Befehl kopieren (ohne Anmeldung)

Im Unraid-Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/SysriX/samba-ad-dc/main/unraid/install-template.sh | bash
```

Danach **Docker → Add Container → Template → samba-ad-dc** wählen, die Werte eintragen
(feste IP, `--hostname` und `--dns` unter *Extra Parameters*) und anwenden.

### Variante B: Template-Datei manuell

[`unraid/samba-ad-dc.xml`](unraid/samba-ad-dc.xml) herunterladen und als
`/boot/config/plugins/dockerMan/templates-user/my-samba-ad-dc.xml` auf den USB-Stick
(Freigabe `flash` → `config/plugins/dockerMan/templates-user/`) kopieren.

### Variante C: Community Applications

Sobald das Template in Community Applications aufgenommen ist, nach `samba-ad-dc` suchen.

## Docker (ohne Unraid)

```bash
docker run -d --name samba-ad-dc \
  --network macvlan-lan --ip 192.168.1.12 \
  --hostname dc2 --dns 192.168.1.10 \
  --cap-add SYS_ADMIN \
  -e SAMBA_MODE=join -e REALM=FIRMA.LOCAL -e DOMAIN=FIRMA \
  -e JOIN_PASSWORD='...' -e DNS_FORWARDER=192.168.1.1 \
  -v /srv/samba/etc:/etc/samba \
  -v /srv/samba/lib:/var/lib/samba \
  -v /srv/samba/log:/var/log/samba \
  ghcr.io/sysrix/samba-ad-dc:latest
```

## Nach dem Beitritt

```bash
docker exec samba-ad-dc samba-tool drs showrepl
docker exec samba-ad-dc samba-tool domain level show
```

SYSVOL wird von Samba nicht per DFS-R repliziert. Es muss einmalig vom Windows-DC kopiert werden
(z. B. robocopy/rsync), danach `samba-tool ntacl sysvolreset`.
Danach FSMO-Rollen übertragen (`samba-tool fsmo transfer --role=all -U Administrator`)
und die Windows-DCs sauber herabstufen.

**Backups:** Den Datenordner (`/var/lib/samba`) nur bei gestopptem Container sichern,
oder im laufenden Betrieb mit `samba-tool domain backup online`.

## Lizenz

Samba steht unter der GPL-3.0-or-later. Die Dateien in diesem Repository (Dockerfile, Skripte,
Template) stehen ebenfalls unter der GPL-3.0-or-later.
