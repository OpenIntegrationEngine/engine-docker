# Verifying images

Every Open Integration Engine image carries proof of who built it, what is in it and what it was built from. You don't need an account, a key or our permission to check any of it.

- [What you can check](#what-you-can-check)
- [Before you start](#before-you-start)
- [1. Check the signature](#1-check-the-signature)
- [2. See what is in the image (SBOM)](#2-see-what-is-in-the-image-sbom)
  - [Answer "are we affected?"](#answer-are-we-affected)
  - [Scan it for known vulnerabilities](#scan-it-for-known-vulnerabilities)
  - [See what changed between two revisions](#see-what-changed-between-two-revisions)
- [3. See how it was built (provenance)](#3-see-how-it-was-built-provenance)
- [4. Deploy exactly what you checked](#4-deploy-exactly-what-you-checked)
- [Enforce it in Kubernetes](#enforce-it-in-kubernetes)
- [What this doesn't prove](#what-this-doesnt-prove)
- [Troubleshooting](#troubleshooting)

## What you can check

| Question | Answered by | Useful for |
|---|---|---|
| Did this project build the image, and is it unchanged? | [Signature](#1-check-the-signature) | Rejecting copies, tampered images and lookalikes |
| What software is inside, and which versions? | [SBOM](#2-see-what-is-in-the-image-sbom) | Security reviews, audits, "are we affected by this CVE?" |
| Which source, base image and engine release was it built from? | [Provenance](#3-see-how-it-was-built-provenance) | Tracing an image back to a commit and a build log |
| Am I running the image I checked? | [Digest](#4-deploy-exactly-what-you-checked) | Change control, identical nodes in a cluster |

How the parts fit together: an image's **digest** is a SHA-256 of its contents. The digest covers the amd64 and arm64 images and the SBOM and provenance attached to each. The **signature** is made on that digest, so one valid signature covers all of them. Moving a tag such as `latest` to a revision doesn't change its digest, so the signature stays valid.

## Before you start

You need Docker with Buildx, [`jq`](https://jqlang.org/) and [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) **v3**. The commands below use these variables; change the tag to the revision you want to check:

```bash
REPO=docker.io/openintegrationengine/engine
TAG=4.7.0-r1
IDENTITY=https://github.com/OpenIntegrationEngine/engine-docker/.github/workflows/publish.yaml@refs/heads/main
ISSUER=https://token.actions.githubusercontent.com
```

The same images are on GitHub's registry, `ghcr.io/openintegrationengine/engine`, with the same digests and their own signatures.

## 1. Check the signature

```bash
cosign verify "$REPO:$TAG" --certificate-identity "$IDENTITY" --certificate-oidc-issuer "$ISSUER" > signature.json
```

It succeeds (exit code 0) only if all of this is true:

- the image was signed by the `publish.yaml` workflow on the `main` branch of this repository, not just by "someone on GitHub";
- the image hasn't changed since it was signed;
- the signature is recorded in the public [Sigstore transparency log](https://docs.sigstore.dev/logging/overview/).

There is no signing key to steal or rotate. GitHub vouches for the workflow run, and Sigstore issues a certificate for it that is valid for a few minutes.

Always pass both `--certificate-` options with these exact values. They are what ties the signature to this project.

Now save the digest that was verified, and use it instead of the tag from here on. A tag can move; a digest can't.

```bash
DIGEST=$(jq -r '.[0].critical.image["docker-manifest-digest"]' signature.json)
IMAGE="$REPO@$DIGEST"
echo "$IMAGE"
```

## 2. See what is in the image (SBOM)

An SBOM (software bill of materials) is a parts list. Each platform has its own, in the standard [SPDX](https://spdx.dev/) 2.3 JSON format. It lists the operating system packages, the Java runtime, and the Java libraries that Engine ships, with their versions.

Save it:

```bash
docker buildx imagetools inspect "$IMAGE" --format '{{json (index .SBOM "linux/amd64").SPDX}}' > oie.spdx.json
```

Use `linux/arm64` for the arm64 image. Keep this file with your change record, or load it into a tool that reads SPDX, such as Dependency-Track.

List everything in it:

```bash
jq -r '.packages[] | "\(.name) \(.versionInfo)"' oie.spdx.json | sort -u | less
```

### Answer "are we affected?"

When a vulnerability is announced, check for the library without starting or even pulling the image:

```bash
jq -r '.packages[] | select(.name | test("log4j"; "i")) | "\(.name) \(.versionInfo)"' oie.spdx.json | sort -u
```

### Scan it for known vulnerabilities

Scanners read the SBOM directly, so you can rescan an image you deployed months ago against today's vulnerability data. With [Trivy](https://trivy.dev/):

```bash
trivy sbom --severity HIGH,CRITICAL oie.spdx.json
```

Expect findings. Some are in libraries that belong to Engine itself, and only an Engine release can update those; report them in the [engine repository](https://github.com/OpenIntegrationEngine/engine/issues). Base image and Java fixes arrive as new image revisions.

### See what changed between two revisions

Useful for approving an update: this shows exactly which packages differ.

```bash
OLD=4.7.0-r1
NEW=4.7.0-r2
packages() {
  docker buildx imagetools inspect "$REPO:$1" --format '{{json (index .SBOM "linux/amd64").SPDX}}' \
    | jq -r '.packages[] | "\(.name) \(.versionInfo)"' | sort -u
}
diff <(packages "$OLD") <(packages "$NEW")
```

No output means the packages are the same.

## 3. See how it was built (provenance)

Provenance is the build's own record, in the [SLSA](https://slsa.dev/) format. It is written by the build tool, not by hand.

```bash
docker buildx imagetools inspect "$IMAGE" --format '{{json (index .Provenance "linux/amd64").SLSA}}' > provenance.json
```

Which build run and which commit:

```bash
jq '{
  build_log: .runDetails.builder.id,
  repository: .buildDefinition.externalParameters.request.root.request.args["vcs:source"],
  commit: .buildDefinition.externalParameters.request.root.request.args["vcs:revision"]
}' provenance.json
```

`build_log` is a link to the GitHub Actions run (GitHub deletes old logs after a while), and `commit` is the exact version of the Dockerfile and scripts.

What went into it:

```bash
jq -r '.buildDefinition.resolvedDependencies[] | "\(.uri)\n    sha256:\(.digest.sha256)"' provenance.json
```

This lists the Eclipse Temurin base image, the Engine release tarball and the build tools, each with its SHA-256.

Check that the Engine tarball is the one that was released:

```bash
VERSION=${TAG%%-*}
FILE="oie_unix_${VERSION//./_}.tar.gz"
RELEASED=$(curl -fsSL "https://github.com/OpenIntegrationEngine/engine/releases/download/v$VERSION/sha256sums" | awk -v f="$FILE" '$2 == f || $2 == "*" f { print $1 }')
BUILT=$(jq -r --arg f "$FILE" '.buildDefinition.resolvedDependencies[] | select(.uri | endswith($f)) | .digest.sha256' provenance.json)
[ -n "$BUILT" ] && [ "$RELEASED" = "$BUILT" ] && echo "match: $BUILT" || echo "MISMATCH"
```

The build makes the same check and stops if it fails.

## 4. Deploy exactly what you checked

Use the digest. Keeping the tag next to it is allowed, and helps people reading the file; Docker uses the digest.

```yaml
services:
  engine:
    image: openintegrationengine/engine:4.7.0-r1@sha256:<digest>
```

An image pinned this way never changes, so you also stop getting security updates until you change it. Watch this repository's [releases](https://github.com/OpenIntegrationEngine/engine-docker/releases) (Watch, Custom, Releases) to hear about new revisions.

## Enforce it in Kubernetes

A [Kyverno](https://kyverno.io/docs/policy-types/image-validating-policy/) policy can refuse any Engine image that this project didn't sign. This one was tested with the Kyverno 1.20 command line tool: it accepts a signed image, and rejects an unsigned one and one signed by another identity.

```yaml
apiVersion: policies.kyverno.io/v1
kind: ImageValidatingPolicy
metadata:
  name: verify-oie-images
spec:
  validationActions: [Deny]
  failurePolicy: Fail
  matchConstraints:
    resourceRules:
      - apiGroups: ['']
        apiVersions: ['v1']
        resources: ['pods']
        operations: ['CREATE', 'UPDATE']
  matchImageReferences:
    - glob: 'docker.io/openintegrationengine/engine*'
    - glob: 'ghcr.io/openintegrationengine/engine*'
  attestors:
    - name: oie
      cosign:
        keyless:
          identities:
            - subject: 'https://github.com/OpenIntegrationEngine/engine-docker/.github/workflows/publish.yaml@refs/heads/main'
              issuer: 'https://token.actions.githubusercontent.com'
        ctlog:
          url: 'https://rekor.sigstore.dev'
  validations:
    - message: 'Image must be signed by the engine-docker publish workflow'
      expression: >-
        images.containers.map(image, verifyImageSignatures(image, [attestors.oie])).all(e, e > 0)
```

Pin images by digest in your manifests, as above. Try the policy with `validationActions: [Audit]` first. It checks `containers`, not init containers.

The Sigstore [policy-controller](https://docs.sigstore.dev/policy-controller/overview/) takes the same identity and issuer, but we haven't tested it with these signatures.

## What this doesn't prove

- **It doesn't mean there are no vulnerabilities.** It tells you what is inside, so that you can check.
- **It doesn't cover how Engine itself was built.** Provenance shows that the image contains the tarball from the Engine release. The tarball isn't signed; its checksum comes from the same release page.
- **The SBOM lists what the scanner recognizes.** Code copied into another JAR without its own metadata can be missed.
- **Older images have none of this.** The 4.5.2 images on Docker Hub were made before this process and are not signed.

## Troubleshooting

| Message | Meaning |
|---|---|
| `no signatures found` | The image isn't signed (for example 4.5.2), or you are using cosign v2. These signatures need v3. |
| `no matching CertificateIdentity found` | It is signed, but not by the identity you gave. Check for typos. If the values are right, don't use the image. |
| Kyverno: `does not have a digest` | Add `@sha256:...` to the image in your manifest. |
