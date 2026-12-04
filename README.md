# docker-wikibase
MediaWiki/Wikibase Docker Image
* Built from the official latest MediaWiki docker image
* With standard and MaRDI extensions preinstalled

* Staging image is built automatically on push to main or on merging a PR
* Production image is only built when pushing a tag

# Generated Container Images

When you run the build orchestration via Docker Bake, the pipeline compiles your code into **4 distinct application images**:

| Image Name | Description / Role |
| :--- | :--- |
| `ghcr.io/mardi4nfdi/wikibase` | The core application container containing MediaWiki and preinstalled extensions. |
| `ghcr.io/mardi4nfdi/apache` | The baseline Apache reverse proxy container configured for the environment. |
| `ghcr.io/mardi4nfdi/apache-assets` | An optimized proxy layer containing static assets extracted straight from the core Wikibase container. |
| `ghcr.io/mardi4nfdi/wikibase-dev` | Extended development environment equipped with extra debugging and testing tools (Git, zip, etc.). |


# Architecture of the Core Wikibase Dockerfile

The primary `wikibase` image is constructed using a Multi-Stage Dockerfile compilation pattern divided into three functional internal steps:

## 1. Fetcher Stage (Internal Ubuntu Helper)
- Creates an ephemeral Ubuntu container environment with git and curl
- Downloads MediaWiki extensions from specified source repositories using `clone_all.sh`
- Removes git artifacts (.git folders) to keep layers clean and optimized

## 2. Composer Stage (Internal MediaWiki Helper)
- Uses the official MediaWiki Docker container as its execution context
- Places the downloaded extensions from the fetcher stage into MediaWiki's extensions directory
- Runs `composer install` to resolve and execute extension-specific software installation steps

## 3. Final Image Target (The resulting `wikibase` Image)
- Creates the final deployment container image based on MediaWiki
- Installs all runtime prerequisite packages
- Copies the assembled MediaWiki framework (including fully installed extensions) from the composer stage
- Adds custom application configurations, endpoints, data layers, and sets up settings templates


# Description of LocalSettings.d directory

The `LocalSettings.d` directory isolates runtime configuration rules. Files are evaluated dynamically based on the deployment tier environment context:

* **Root of `LocalSettings.d/`**: Contains global baseline configuration templates (e.g., `Wikibase.php`, `CirrusSearch.php`) loaded across all pipeline layers.
* **`staging/`**: Contains target configuration layers (such as test overrides and custom captcha engines) injected exclusively during staging builds.
* **`prod/`**: Contains target infrastructure parameters (including production performance logging frameworks and live SPARQL configurations) executed strictly within live release tags.

Loading order: `LocalSettings.php` includes the root `LocalSettings.d/*.php` files in alphabetical order (the glob is *not* recursive). The subdirectory matching `$DEPLOYMENT_ENV` is then included by `zzz_deployment_env.php`, which is named so that it sorts last — the tier-specific files are therefore loaded after every baseline file and genuinely override it. Keep that name sorting last when adding new files to the root of `LocalSettings.d`.

`000_logging.php` sorts first for the opposite reason: MediaWiki fixes its logger on the first log call, so the logging setup must run before any other file can log. It writes every log record to stderr as one JSON line (Logstash format). When `MW_LOGSTASH_HOST` is set, it also sends each record by UDP to Logstash, which stores it in OpenSearch (see `charts/logstash` in portal-k8s). Channels in `$wmgDebugChannels` log from debug on, all others from warning on.

# Create a release

A release builds the production image and opens the production PR in portal-k8s.

1. Wait until the build of the commit on `main` has finished.
2. Create the release; this bumps the patch version of the latest release:
```bash
gh release create "$(gh release view --repo MaRDI4NFDI/docker-wikibase --json tagName -q .tagName | awk -F. -v OFS=. '{$3++; print}')" --repo MaRDI4NFDI/docker-wikibase --target main --generate-notes
```

Creating the release in the GitHub UI works the same way.

# Overview of the Shell-scripts 

|shellscript  | description                                      |
| ----------- | ------------------------------------------------ |
|clone-all.sh|clone all extensions from github with the correct branch|
|add_patch.sh|add a Gerrit change as a patch for the build, see "Adding patches"|
|apply_patches.sh|apply the patches below `patches/` during the build, called by clone_all.sh|
|wait-for-it.sh|wait for ports in other containers to be actually available (not the same as waiting that the container has started)|
|entrypoint.sh|Entrypoint of the container, installs the wiki's maintenance/install scripts|
|extra-install.sh|creates elastic search index and OAuth settings for Quickstatements|

# Adding extensions
To install and activate a new extension you have to:

* Add it to the `clone_all.sh` script in the `EXTENSIONS` array.

Entries use the format:

```bash
"name|branch|repo-override"
```

Rules:

* If `branch` is omitted, `WMF_BRANCH` is used.
* `${REL_BRANCH}` is the newest MediaWiki release branch below `WMF_BRANCH`.
  The weekly *Update WMF Branch* workflow
  (`.github/scripts/update_branches.sh`) updates both. It only picks a
  release branch that core and every extension on `${REL_BRANCH}` have.
* If `repo-override` is omitted, the standard Wikimedia extension URL is used:
  `https://github.com/wikimedia/mediawiki-extensions-${name}.git`
* For ProfessionalWiki repositories, the shorthand
  `professionalwiki:<repo>` may be used.

Examples:

```bash
# Standard Wikimedia extension on WMF_BRANCH
"AdvancedSearch"

# Wikimedia extension on a different branch
"DataTransfer|${REL_BRANCH}"

# ProfessionalWiki extension
"ExternalContent|master|professionalwiki:ExternalContent"

# Custom repository
"AWS|master|https://github.com/edwardspec/mediawiki-aws-s3.git"
```

* Activate and configure it as required with a corresponding `.php` file placed either directly in the root of `LocalSettings.d` (for global base settings) or inside the `staging/` or `prod/` subdirectories.

# Adding patches

Use a patch for a Gerrit change that is not in `WMF_BRANCH` yet.
`apply_patches.sh`, called at the end of `clone_all.sh`, applies every
`*.patch` file below `patches/` after all repositories are cloned. The
folder of a patch mirrors the folder it applies to:

| Patch folder | Applies to |
| --- | --- |
| `patches/mediawiki/` | MediaWiki core |
| `patches/mediawiki/extensions/<name>/` | the extension `<name>` |
| `patches/mediawiki/skins/<name>/` | the skin `<name>` |

To add one, pass its Change-Id or change number to `add_patch.sh`:

```bash
./add_patch.sh Idf8918f98ea351075173a28694d6700eb1e8f135
```

The script downloads the current patch set of the change on master,
stores it as `<change number>-<subject>.patch` in the matching folder
and checks that it applies to a fresh clone of that repository on
`WMF_BRANCH`. Run it again to update a patch to a newer patch set; it
replaces the older file. If the change is already part of
`WMF_BRANCH`, it deletes the patch instead.

Patches are applied in alphabetical order of their paths. The build
fails if a patch no longer applies, and the error names the patch:

* "is already part of ... on `WMF_BRANCH`": the change was merged and
  reached `WMF_BRANCH`. `./add_patch.sh <change number>` deletes the
  patch.
* "does not apply": first check whether the change, or a version of
  it, is already in `WMF_BRANCH`; if so, remove the patch with
  `./add_patch.sh --delete <change number>`. Otherwise rebase the
  change on Gerrit and refresh the patch with
  `./add_patch.sh <change number>`.

# Local Building and Execution with Docker Bake

This repository utilizes a centralized `docker-bake.hcl` configuration. This architecture enforces strict build-time dependencies directly within the Docker build engine (Buildx). Downstream targets like `apache-assets` and `wikibase-dev` securely read compiled image metadata right from your local cache memory. This completely blocks network lookups to GitHub Packages (`ghcr.io`) and prevents local image or architecture conflicts.

### 1. Build All Images Locally
To compile the entire multi-container stack (`wikibase`, `apache`, `apache-assets`, and `wikibase-dev`) at once, run:
```bash
docker buildx bake --load
```
*Note: The `--load` flag ensures that the compiled image layers are exported directly out of the build cache into your local standard Docker Desktop daemon list.*

### 2. Build Specific Service Targets
You can compile individual image variations by passing their defined target keys:

* **Build the development image only:**
  ```bash
  docker buildx bake wikibase-dev --load
  ```
* **Build the assets proxy configuration only:**
  ```bash
  docker buildx bake apache-assets --load
  ```

### 3. Testing Specific Production/PR Tags Locally (`IMAGE_TAG`)
The configuration reads the environment dynamically. If you want to simulate a specific release version (e.g., `1.23.4`) or pull request layout locally without running the online GitHub Actions pipeline, prefix your command with the `IMAGE_TAG` variable:

```bash
IMAGE_TAG=1.23.4 docker buildx bake --load
```

# Pushing Local ARM64 Builds to GHCR (Manual)

If you need to share your locally compiled Apple Silicon (`arm64`) images on GitHub Packages manually, you can bake and push them using the `IMAGE_TAG` environment variable.

### 1. Authenticate with GHCR via GitHub CLI (`gh`)
```bash
gh auth login --scopes write:packages
gh auth token | docker login ghcr.io -u "\$(gh api user --jq .login)" --password-stdin
```

### 2. Build and Push All 4 Variants with an ARM64 Tag
```bash
B_TAGS='{"tag-names":["1.47.9-arm64"]}' docker buildx bake --push
```
