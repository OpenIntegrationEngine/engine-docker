# Open Integration Engine

An open source integration engine for healthcare, and a community-driven continuation of Mirth Connect. It connects healthcare systems over HL7, DICOM, databases, files, web services and more.

- **Website:** [openintegrationengine.org](https://openintegrationengine.org)
- **Full documentation for these images:** [engine-docker on GitHub](https://github.com/OpenIntegrationEngine/engine-docker#readme)
- **Help:** [Discord](https://discord.gg/azdehW2Zrx)
- **Report a problem:** [with the images](https://github.com/OpenIntegrationEngine/engine-docker/issues), or [with Engine itself](https://github.com/OpenIntegrationEngine/engine/issues)

## Quick start

```bash
docker run --name myengine -d -p 8443:8443 openintegrationengine/engine
```

Then connect the Administrator to `https://localhost:8443` and log in as `admin`. Since 4.7.0, the first password is random and is printed in the log:

```bash
docker logs myengine | grep 'Initial admin password'
```

To choose it yourself, set `_MP_SERVER_INITIALADMINPASSWORD` before the first start. In 4.6.0 the password is `admin`; change it.

This uses the built-in Derby database, which is for trying Engine out. For production, use an external database, as in the example below.

## Which tag should I use?

| Image | Tags | Choose it when |
|---|---|---|
| **JRE on Ubuntu 24.04** (default) | `latest`, `4.7`, `4.7.0`, `4.7.0-r1` | You want the standard image |
| JDK on Ubuntu 24.04 | `latest-jdk`, `4.7-jdk`, `4.7.0-jdk`, `4.7.0-jdk-r1` | You need JDK tools such as `jcmd` for troubleshooting |
| JRE on Alpine | `latest-alpine`, `4.7-alpine`, `4.7.0-alpine`, `4.7.0-alpine-r1` | You want a slightly smaller image |

All images are for `linux/amd64` and `linux/arm64`. 4.6 and 4.7 use Java 21.

- **Production: pin a revision**, such as `4.7.0-r1`, or a digest. It never changes.
- `4.7.0` gets operating system and Java security updates for Engine 4.7.0 each time you pull it.
- `latest` moves to each new Engine version, and extensions built for one version may not load in the next. Use it only to try Engine out.
- The 4.5.2 tags are old images. They are not updated or signed.

## Updates are automatic

When the base image gets security fixes, or Engine has a new release, new images are built, tested, signed and released **automatically**:

1. A new revision, such as `4.7.0-r2`, is published as a candidate. If a test fails, nothing is published.
2. After a waiting period (48 hours for base image updates, up to 7 days for a new Engine release), `4.7.0`, `4.7` and `latest` move to it.
3. A maintainer can block it during that time. If a candidate breaks something for you, [report it](https://github.com/OpenIntegrationEngine/engine-docker/issues/new?template=image-candidate-problem.yml).

Running containers never change by themselves. See the [candidates and releases](https://github.com/OpenIntegrationEngine/engine-docker/releases), and [how updates work](https://github.com/OpenIntegrationEngine/engine-docker#automatic-updates).

## Security: check it yourself

Every image revision has:

- a **signature** that shows this project built it and nobody changed it since;
- an **SBOM**, a parts list of the operating system packages, Java and Java libraries inside, with versions;
- **provenance**: the exact source commit, build log, base image and Engine release it was built from.

Check the signature with [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) v3:

```bash
cosign verify docker.io/openintegrationengine/engine:4.7.0 \
  --certificate-identity https://github.com/OpenIntegrationEngine/engine-docker/.github/workflows/publish.yaml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

List what is inside:

```bash
docker buildx imagetools inspect openintegrationengine/engine:4.7.0 --format '{{json (index .SBOM "linux/amd64").SPDX}}' \
  | jq -r '.packages[] | "\(.name) \(.versionInfo)"' | sort -u
```

**[Verifying images, step by step](https://github.com/OpenIntegrationEngine/engine-docker/blob/main/docs/VERIFYING.md)** covers scanning for vulnerabilities, comparing revisions, tracing an image to its source and enforcing signatures in Kubernetes.

Engine runs as an unprivileged user (uid 1000) and needs no Linux capabilities, so you can drop them all, as in this example.

## Docker Compose with PostgreSQL

```yaml
services:
  engine:
    image: openintegrationengine/engine:4.7.0
    environment:
      DATABASE: postgres
      DATABASE_URL: jdbc:postgresql://db:5432/enginedb
      DATABASE_USERNAME: enginedb
      DATABASE_PASSWORD: change-me
      KEYSTORE_STOREPASS: change-me-too
      KEYSTORE_KEYPASS: change-me-too
      VMOPTIONS: -Xmx1g
    ports:
      - "8443:8443"
    volumes:
      - appdata:/opt/engine/appdata
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    depends_on:
      db:
        condition: service_healthy

  db:
    image: postgres:17
    environment:
      POSTGRES_DB: enginedb
      POSTGRES_USER: enginedb
      POSTGRES_PASSWORD: change-me
    volumes:
      - db:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U enginedb"]
      interval: 5s
      retries: 20

volumes:
  appdata:
  db:
```

## Common settings

| Variable | What it sets |
|---|---|
| `DATABASE` | `derby` (default), `postgres`, `mysql`, `oracle` or `sqlserver` |
| `DATABASE_URL`, `DATABASE_USERNAME`, `DATABASE_PASSWORD` | The database connection |
| `KEYSTORE_STOREPASS`, `KEYSTORE_KEYPASS` | Keystore passwords |
| `VMOPTIONS` | JVM options, separated by commas, e.g. `-Xmx1g,-Duser.timezone=UTC`. The default heap is 256 MB |
| `SERVER_ID` | A fixed server ID |
| `_MP_...` | Any other `mirth.properties` setting: `.` becomes `_`, and `-` becomes `__`. For example, `_MP_HTTP_PORT` sets `http.port` |

| Path | What it is for |
|---|---|
| `/opt/engine/appdata` | Keystore and server ID. Keep it in a volume |
| `/opt/engine/custom-extensions` | Extension `.zip` files to install at startup |
| `/certificates` | Extra CA certificates, with `USE_SYSTEM_CA_CERTS=1` |
| `/run/secrets/mirth_properties` | A Docker secret with `mirth.properties` settings, to keep passwords out of the environment |

All settings are described in the [full documentation](https://github.com/OpenIntegrationEngine/engine-docker#environment-variables).

## Known issue in 4.6.0 and 4.7.0

Web Service Listeners answer every SOAP request with HTTP 500 on Java 21. Until a release has the fix, set `VMOPTIONS` as described in [this workaround](https://github.com/OpenIntegrationEngine/engine/issues/509#issuecomment-6387478530).

## License

[Mozilla Public License 2.0](https://www.mozilla.org/en-US/MPL/2.0/). As with all Docker images, these also contain other software under its own licenses; the SBOM lists what is included.
