# Trendy Workflow Actions

## Approved package repositories

The reusable build and deploy workflows log in to CodeArtifact after Node.js setup and before any caller-supplied commands. Both use
`ION-Analytics/iona-central-package-repository/actions/codeartifact-login@5976abfc47edd22f04a7c22a0ef780a777042d83`
with the read-only role `arn:aws:iam::159860816451:role/live-iona-central-package-repository-ci-reader`.
The action configures npm, pnpm, Yarn, pip and uv without replacing the job's AWS build/deploy credentials.

Callers must grant `id-token: write` and `contents: read` to the reusable workflow job. The reader role must trust the calling repository,
and runners need bash, curl (7.75 or later; older curl needs the AWS CLI) and network access to AWS STS and CodeArtifact.

By default, the workflows use CodeArtifact only; they do not configure GitHub Packages scopes. The login action uses
`npmrc-path: .npmrc` to append the approved registry and read-only CodeArtifact credentials to the workspace file. This
compatibility path keeps existing Docker builds that mount workspace `.npmrc` working; no manual registry rewrite or
credential-file concatenation is needed. Both npm credential files are removed with `if: always()` after caller commands finish,
including on failure.
npm's default `replace-registry-host` (`npmjs`) rewrites `registry.npmjs.org` lockfile URLs to the
approved registry; do not set it to `always`, because that also rewrites scoped GitHub Packages URLs to CodeArtifact. Unscoped
registry misses fail the install rather than falling back to npmjs or JFrog. Third-party versions (including transitive
dependencies) must be approved before callers migrate.

For callers not yet migrated from GitHub Packages, `codeartifact-only: false` temporarily restores GitHub scope mappings and
requires `NPM_ACCESS_TOKEN`. This is a compatibility mode only; new callers must use the default CodeArtifact-only behavior.
Remove this switch and the associated token after every caller has migrated.

`IONA_GITHUB_PLATFORM_TOKEN` is preferred for caller commands that need GitHub access; callers may also pass a token through the
`IONA_GITHUB_TOKEN` secret. The command action exposes the selected token as `IONA_GITHUB_TOKEN`; it also sets `GITHUB_TOKEN`
temporarily for compatibility. Some existing callers pass
`NPM_ACCESS_TOKEN` only for private Git operations, so it remains a temporary fallback, along with its legacy GitHub Packages
use when `codeartifact-only: false`. New callers should use `IONA_GITHUB_PLATFORM_TOKEN`/`IONA_GITHUB_TOKEN`; neither is needed for
CodeArtifact dependency installs.

The `create-npmrc`, `create-ion-analytics-npmrc` and `create-jfrog-npmrc` inputs remain accepted but are ignored. They are
deprecated and should be removed from callers. `NPM_JFROG_TOKEN` is also retained temporarily for workflow-call compatibility but
is not used.

### Caller responsibilities

The login applies to package managers on the runner. Callers must not override its registry settings in their commands. Yarn-specific
scoped registry settings and lockfiles, pip extra indexes, direct URL/Git dependencies and installs inside containers need migration in
the consuming repository; the login does not rewrite those files or configure container environments.
In default mode, lockfile entries for `@mergermarket` and `@ion-analytics` packages can keep their GitHub Packages download URLs.
In `codeartifact-only` mode, regenerate GitHub-specific entries against CodeArtifact after verifying that the exact packages and
versions are available. Also regenerate entries for other provider-specific paths: changing the registry host alone does not
translate those paths to CodeArtifact package endpoints. Review lockfile version and integrity changes before committing.

For Docker builds, pass the workspace `.npmrc` as a BuildKit secret:

```sh
docker build --secret id=npmrc,src=.npmrc .
```

By default the project `.npmrc` contains the CodeArtifact token only. In legacy mode it also contains GitHub Packages settings.
Do not copy it into an image layer.
Mount it in the project working directory only for the install:

```dockerfile
# WORKDIR /app
RUN --mount=type=secret,id=npmrc,target=/app/.npmrc,required=true \
    npm ci
```

For a standalone job that does not need the workspace file or GitHub Packages scopes, prefer the login action's default output:

```sh
docker build --secret "id=npmrc,src=$NPM_CONFIG_USERCONFIG" .
```

CodeArtifact reader credentials cannot publish. Callers that publish must retain separate registry-specific publishing
credentials or use the approved CodeArtifact publisher role and publishing configuration; do not use the reader config for publish.

Do not commit either npm config or put their tokens in build arguments, image layers or artifacts. Runner-level configuration is
not a network enforcement boundary; runner egress restrictions are needed to prevent arbitrary build commands bypassing CodeArtifact.
