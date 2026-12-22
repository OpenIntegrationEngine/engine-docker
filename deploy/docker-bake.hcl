# Build definition for the Open Integration Engine images.
#
# Run from the deploy/ directory:
#   docker buildx bake --print                                   # show the resolved build
#   docker buildx bake                                           # every variant, amd64 + arm64
#   docker buildx bake jre-noble --set '*.platform=linux/amd64' --load
#
# Any variable below can be overridden from the environment, e.g.
#   OIE_VERSION=4.6.0-rc1 OIE_RELEASE_SHA256=<sha256> docker buildx bake

variable "OIE_VERSION" {
  default = "4.7.0"
}

# Upstream release tarball and its sha256 from the release's sha256sums asset.
variable "OIE_RELEASE_URL" {
  default = "https://github.com/OpenIntegrationEngine/engine/releases/download/v${OIE_VERSION}/oie_unix_${replace(OIE_VERSION, ".", "_")}.tar.gz"
}

variable "OIE_RELEASE_SHA256" {
  default = "ab08558873dc6be1e474afaacc46efe94d29c945cd3381c10d0ae548ecb429de"
}

# Java version of each OIE minor version. A minor keeps its Java version for life,
# so base image updates never move a released version to a new Java. Add a line
# for each new minor; one without a line gets DEFAULT_JAVA. tags.sh reads this
# too, so keep one entry per line.
variable "DEFAULT_JAVA" {
  default = "21"
}

variable "JAVA_VERSIONS" {
  default = {
    "4.6" = "21"
    "4.7" = "21"
  }
}

# Base images, by Java version and variant.
variable "BASE_IMAGES" {
  default = {
    "21-jre-noble"  = "eclipse-temurin:21.0.13.1_2-jre-noble@sha256:24993b031606539deb2743c4623a63285995177fcabbf8f99378a241dddab5f7"
    "21-jdk-noble"  = "eclipse-temurin:21.0.13.1_2-jdk-noble@sha256:94b1944cddd1829ecf6adec6f7b0dd9eb8727320d91309cf053ee9429baf5630"
    "21-jre-alpine" = "eclipse-temurin:21.0.13.1_2-jre-alpine@sha256:5d7689f47d670aca766b9503a70bccc2d73b4eb9221ae8f714ae958313c4ce70"
  }
}

function "base_image" {
  params = [variant]
  result = BASE_IMAGES["${lookup(JAVA_VERSIONS, join(".", slice(split(".", OIE_VERSION), 0, 2)), DEFAULT_JAVA)}-${variant}"]
}

# Image revision (the N in -rN); empty for local builds.
variable "REVISION" {
  default = ""
}

# engine-docker commit the image is built from; empty for local builds.
variable "GIT_SHA" {
  default = ""
}

group "default" {
  targets = ["jre-noble", "jdk-noble", "jre-alpine"]
}

target "_common" {
  context    = "."
  dockerfile = "Dockerfile"
  target     = "engine"
  platforms  = ["linux/amd64", "linux/arm64"]
  args = {
    OIE_RELEASE_URL    = OIE_RELEASE_URL
    OIE_RELEASE_SHA256 = OIE_RELEASE_SHA256
  }
  labels = {
    "org.opencontainers.image.version"  = REVISION != "" ? "${OIE_VERSION}-r${REVISION}" : OIE_VERSION
    "org.opencontainers.image.revision" = GIT_SHA != "" ? GIT_SHA : null
  }
}

target "jre-noble" {
  inherits = ["_common"]
  args = {
    BASE_IMAGE = base_image("jre-noble")
    DISTRO     = "noble"
  }
  tags = ["oie-engine:local-jre-noble"]
}

target "jdk-noble" {
  inherits = ["_common"]
  args = {
    BASE_IMAGE = base_image("jdk-noble")
    DISTRO     = "noble"
  }
  tags = ["oie-engine:local-jdk-noble"]
}

target "jre-alpine" {
  inherits = ["_common"]
  args = {
    BASE_IMAGE = base_image("jre-alpine")
    DISTRO     = "alpine"
  }
  tags = ["oie-engine:local-jre-alpine"]
}
