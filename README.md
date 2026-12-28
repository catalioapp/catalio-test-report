# Catalio Test Report

Posts JUnit XML test results to [Catalio](https://catalio.ai), so the acceptance criteria your tests cover show whether those tests ran, passed, failed or were skipped on each commit.

The default JUnit step is best effort. If Catalio is unreachable, the credential is wrong, or no report is found, it logs why and exits 0.

## GitHub Actions OIDC

Before switching, ask your Catalio administrator to arrange enrollment of the
repository, workflow filename and allowed events with Catalio. Keep the existing
repository-scoped credential active in Catalio. Its secret is unnecessary in
GitHub. Connecting the repository alone does not enable uploads. PR uploads
require an active GitHub connection with pull request read access.

Grant the reporting job permission to
request an identity token and omit both credential inputs. Use a trusted job
with jq installed. Supported events are push, pull_request, merge_group,
schedule and workflow_dispatch. Only grant this permission to jobs whose steps you trust.
The action requests a short-lived GitHub token for `https://catalio.ai/ci`
and sends it directly to Catalio. Fork PRs are unsupported.

```yaml
# Inside a job that generates JUnit reports
permissions:
  contents: read
  id-token: write
steps:
  # ... checkout and run tests ...
  - uses: catalioapp/catalio-test-report@v2
    if: always()
    with:
      reports: reports/*.xml
```

## Existing credentials and custom URLs

Supplying both inputs keeps the original flow even if OIDC is available.
A partial credential or failed OIDC request skips JUnit-only reporting and fails any step requesting coverage. OIDC requires the default Catalio URL.

1. In Catalio, open **Settings → API Credentials → Create Credential**, choose the repository this workflow runs in, and copy the client ID and secret. Test results are only accepted from a credential scoped to the repository they come from.
2. Add them to the repository as the secrets `CATALIO_CLIENT_ID` and `CATALIO_CLIENT_SECRET`.
3. Add the step after your tests, with `if: always()` so failing runs are reported too:

```yaml
- name: Run tests
  run: npm test -- --reporters=default --reporters=jest-junit

- name: Report test results to Catalio
  if: always()
  uses: catalioapp/catalio-test-report@v1
  with:
    client-id: ${{ secrets.CATALIO_CLIENT_ID }}
    client-secret: ${{ secrets.CATALIO_CLIENT_SECRET }}
```

## LCOV coverage (unreleased)

Use the same job permissions and enrollment as above. Pin a revision containing
coverage support. The original v2 release only supports JUnit.

```yaml
- uses: catalioapp/catalio-test-report@<commit-sha>
  with:
    mode: both
    reports: reports/*.xml
    report: coverage/lcov.info
    flags: unit
```

Use `mode: coverage` to skip XML discovery. In `both` mode the action authenticates
once and uploads coverage first. A missing or invalid coverage file, failed
authentication or rejected coverage upload fails the step. JUnit remains best
effort. For a PR or merge group with no coverage changes, use `mode: coverage`
and `carry: 'true'` alone to reuse the base commit's coverage.

## Inputs

| Input           | Default                       | What it does                                                                                                                |
| --------------- | ----------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `mode` | `junit` | Choose `junit`, `coverage` or `both`. |
| `report` | | Path to one LCOV file. |
| `flags` | | Provide at least one flag for LCOV file uploads. Separate flags with spaces or newlines. The file uploads once per flag. Omit flags for carry-only uploads. |
| `parts` | Flag count | Total number of coverage uploads across jobs in this run. Use distinct flags per job. |
| `carry` | `false` | Carry all coverage from the base. Omit report, flags and parts when true. |
| `client-id`     |                               | Client ID of a repository-scoped Catalio API credential                                                                     |
| `client-secret` |                               | Its secret                                                                                                                  |
| `reports`       | `**/TEST-*.xml **/junit*.xml` | Globs for the XML files to post, separated by spaces or newlines. `node_modules`, `deps` and `_build` are skipped at any depth |
| `suite`         | file name                     | `unit`, `integration`, `ui` or `e2e`. Unset, each file's name is sent and anything unrecognised is recorded as `e2e`        |
| `app-version`   | detected                      | The tag being built, then `git describe --tags`, then the `version` in `package.json` or `mix.exs`, then `unknown`          |
| `run-key`       |                               | Added to the run id. Set it in matrix jobs that write reports to the same path, or the second job's results replace the first's |
| `base-url`      | `https://catalio.ai`          | Your Catalio URL                                                                                                            |

Commit, branch, pull request number and a link back to the run come from the workflow context. On `pull_request` events the PR's head commit is used, not the merge commit GitHub builds.

## Linking tests to acceptance criteria

Catalio identifies a test by its file and name. To keep a test's history through renames and moves, start its name with the `CT-` id Catalio gives it, for example `CT-1042 rejects an expired token`.

## Requirements

Needs bash 4 or later and `curl`, which GitHub's Linux runners have. On macOS, `/bin/bash` is 3.2, so put a newer bash first on `PATH`. `jq` is used when present.
