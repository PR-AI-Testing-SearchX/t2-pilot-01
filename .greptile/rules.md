# propRT review guide

Purpose: these are bug classes that caused real failures at propRT. Check each PR for them.
Report bugs only. Do not report style.
Give the file and line for each finding.

## GitHub Actions and CI

**A skipped step's output compares equal to zero**
Check: an `if:` that compares `steps.X.outputs.Y == '0'` (or `== ''`) without a condition that step X ran. Why: the output of a skipped step is null, and `null == '0'` is true. The guarded step then runs on the wrong path.

**A bare zero is falsy in expressions**
Check: `${{ inputs.x || default }}` or a similar fallback where `0` is a valid value. Why: `0` is falsy, so the expression takes the default. A fetch depth of 0 became a depth-1 clone.

**An auto-apply guard must compare the attribute, not the action shape**
Check: a guard that classifies a plan as safe from its list of resource actions. Why: different changes can give the same action shape. An image-only guard must compare the `image` attribute in the plan JSON.

**A digest bump can hide a major release**
Check: a `FROM` line, or a container image reference, with a digest but no version tag. Why: the tool then tracks `latest`. A "digest" PR moved to a new major release that removed a binary, and the service crash-looped.

**Tool versions in images and in CI move together**
Check: a change to the OpenTofu version in a Dockerfile without the same change to the CI version variable, or the reverse. Why: one binary writes the state that the other reads.

## IAM, SCPs and OIDC

**SCP `aws:PrincipalArn` matches the IAM role ARN**
Check: SCP exceptions that use `arn:aws:sts::…:assumed-role/…` patterns. Why: for SSO sessions the key holds the IAM role ARN (`arn:aws:iam::*:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_<set>_*`). An sts pattern never matches.

**An IAM allow cannot fix an SCP deny**
Check: an IAM grant added to fix an AccessDenied that an SCP or a Control Tower control causes. Why: an explicit deny in an SCP always wins. The grant changes nothing.

**Region-deny exemptions need every deny layer**
Check: a change that calls a us-east-1-only API (for example CloudFront metrics) or a global endpoint (for example a global Bedrock inference profile). Why: the region SCP and the Control Tower region control both deny these calls. Global inference sends `aws:RequestedRegion = unspecified`.

**Tag-enforcement denies must not use `Resource: "*"` for EC2 creates**
Check: SCP or IAM statements that deny on a null `aws:RequestTag` with `Resource: "*"`. Why: EC2 creates also authorise against the parent VPC ARN, which has no request tags. Scope the deny to the created resource ARN types.

**OIDC trust must match the repository's subject format**
Check: a new IAM trust for a GitHub repository with a classic `repo:ORG/REPO:` subject. Why: newer repositories send an ID-stamped subject (`repo:ORG@id/REPO@id:…`). A classic trust fails with a generic "Not authorized".

**Do not replace an IAM Identity Center permission set in place**
Check: a rename or other change that forces replacement of `aws_ssoadmin_permission_set`, or a removal of a set that still has account assignments. Why: sessions lose their permissions when the policies detach mid-apply. Create the new set first, move assignments, then remove the old set.

**A CI role that creates a log group with a CMK needs `kms:DescribeKey`**
Check: a role that runs `CreateLogGroup` with `--kms-key-id` and has only `logs:*` actions. Why: the call checks the key as the caller. A key policy for the logs service is not enough.

**Trusted roles must keep their identity**
Check: a plan or upstream change that replaces an IAM role that other accounts trust by literal ARN. Why: trusts pin the role's unique ID. A replacement, even with the same name, breaks every trust.

## Secrets and state

**PR-planned roots read no secret values**
Check: `data "aws_ssm_parameter"` on a SecureString, `aws_secretsmanager_secret_version` reads, or secret arguments that land in state. Also `kms:Decrypt` for a plan role. Why: a PR author controls plan-time code and can exfiltrate any value the plan reads. Use ARN-only container secrets, `ephemeral` blocks or out-of-band seeding.

**Sensitive is not write-only**
Check: a secret that feeds a provider attribute marked sensitive but not write-only. Why: the value lands in state, and the plan role can read state. Prefer write-only attributes with an `ephemeral` source.

**Exemptions from the secret-in-state guard stay on their target**
Check: a change to the `secret_id` of a block that the secret-version guard exempts. Why: the exemption matches the block name only. Only review stops a retarget.

**Code that a PR author controls holds no admin credentials**
Check: a workflow or script that runs on PR content and holds an admin token, an IdP owner credential or secret decrypt rights. Why: anyone who can open a PR can then use that credential.

**Subscription endpoints are bearer secrets**
Check: a new SNS HTTPS or email subscription to an integration URL in an account where the plan role does not deny `cloudtrail:LookupEvents` and subscription reads. Why: CloudTrail Event history keeps the endpoint in plain text for 90 days. ReadOnlyAccess can read it there.

**Do not put full Secrets Manager ARNs in docs**
Check: docs or plans that contain a secret ARN with its random suffix. Why: the secret scanner flags the suffix as an API key, and the hook then blocks every push from every branch.

## OpenTofu and Terraform

**Removing an attribute does not revert it**
Check: a diff that removes an optional attribute (for example `state = "DISABLED"`) to undo a change. Why: the tool stops managing the attribute and the plan shows no changes. Set the wanted value explicitly.

**Preconditions run at plan, not at `tofu validate`**
Check: tests or "done when" claims that use `tofu validate` to prove a `precondition` guard. Why: `tofu validate` does not evaluate the condition. Only a plan proves the guard.

**Roots consume modules only through pinned git refs**
Check: a root `source` with a relative path or without `?ref=vX.Y.Z`. Check shared modules for OpenTofu-only syntax. Why: an unpinned root changes when the module changes. Shared modules must also run on HashiCorp Terraform.

**Module defaults are production-safe**
Check: a module default for deletion, retention, apply timing or destroy flags that suits dev or test. Why: production inherits the default during a later unrelated change. Dev and test must override it explicitly.

**Environments share no resources**
Check: an environment root that reuses another environment's topic, key, bucket, database, network or identity tenant. Why: sharing couples blast radius and teardown. A key or document that is an account-level singleton needs an explicit grant to each environment.

**Interface changes reach every consumer**
Check: a renamed or removed variable, output, module, flag or tag key. Grep for the old name in `examples/`, READMEs, runbooks, workflows and other repositories. Why: a reviewer of the diff cannot see stale files that nobody edited. Other repositories consume modules by pinned ref.

**Upstream major bumps can replace resources**
Check: a major version bump of an upstream module or provider, mainly in roots that CI does not plan. Why: new default names can replace IAM roles, and new provider requirements need a refreshed `.terraform.lock.hcl`.

**`for_each` keys must be known at plan time**
Check: a `for_each` keyed on IDs or other values that only exist after apply. Why: the plan stops with an unknown key error on the first create.

**Do not swap a rule's source group and destroy that group in one apply**
Check: a plan that changes `referenced_security_group_id` away from a group and destroys the group. Why: the destroy can run first and hang on `DependencyViolation` until the apply fails. Apply the rule change first.

**A Lambda environment on a CMK the plan role cannot decrypt drifts every night**
Check: a new Lambda with `kms_key_arn` set. Why: the plan role reads the environment as empty and plans to add it each run. Keep the environment free of secrets and use the AWS-managed key.

## Atlantis

**Server config must parse with the real binary**
Check: changes to the Atlantis server-side repo config or server flags, without evidence that the pinned image starts with them. Why: an unknown key (for example `policies_passed` in `apply_requirements`) crash-loops the server. Also, `atlantis.yaml` settings override server flags.

**A plan that the diff does not explain is a defect**
Check: an Atlantis plan with more changes than the PR diff, compared with the PR body's expected plans. Why: Atlantis plans the PR head, not the head merged with `main`. A stale branch reverts merged work, and known scheduled drift also shows in full plans.

**PR text can make the WAF drop webhooks**
Check: a PR title, body or comment with `../` or XML tags with `xmlns` attributes. Why: WAF body rules block the GitHub webhook, and Atlantis then posts no status. Put such text in prose or a placeholder.

## AWS networking and WAF

**A new webhook path needs its own WAF waiver**
Check: a new inbound webhook path behind the edge WAF without an entry in the body-rule exemption list. Why: the waivers cover named paths only. Webhook bodies on other paths trip the managed body rules.

## AWS services

**An encrypted SNS topic must let the publisher use its key**
Check: an SNS topic on a CMK that an EventBridge rule, alarm or other service publishes to. Why: without a key policy grant for the service, every publish fails and the alert never arrives.

**S3 replication of SSE-KMS objects needs three changes**
Check: a replication rule for SSE-KMS sources. It needs `sse_kms_encrypted_objects` enabled, `kms:Decrypt` on the source key and, across accounts, a key policy statement. Why: the rule silently skips SSE-KMS objects. A probe with a different encryption type gives a false pass.

**Security Hub automation rules are regional**
Check: an automation rule in the home region that must act on findings aggregated from linked regions. Why: the rule does not apply to aggregated findings.

**GuardDuty refuses conflicting runtime features**
Check: an `UpdateOrganizationConfiguration` request that sends `EKS_RUNTIME_MONITORING` and `RUNTIME_MONITORING` together. Why: the API refuses the request.

**CodeDeploy-controlled ECS services refuse forced deployments**
Check: scripts or runbooks that use `--force-new-deployment` on a service with the `CODE_DEPLOY` controller. Why: the call fails. Recycle tasks through a deployment.

**A read-only root filesystem stops ECS Exec**
Check: a change that relies on ECS Exec for a task with `readonlyRootFilesystem = true`. Why: the execute-command agent cannot start, so ECS Exec does not work.

**Changing the Identity Center identity source changes the SCIM endpoint**
Check: a change of identity provider that keeps the SCIM endpoint URL and token as constants. Why: the new provider has a new provisioning tenant and token. The old endpoint stops existing.

## Monitoring and alerting

**Alarm metric names and dimensions must exist**
Check: a CloudWatch alarm whose metric name, namespace or dimensions do not match what the service publishes. Why: the alarm stays in INSUFFICIENT_DATA and never fires.

**An unconfirmed SNS email subscription disappears**
Check: an email subscription to an address that does not exist yet or that nobody accepts. Why: SNS removes an unconfirmed subscription after 3 days, and the route dies without notice.

## Tailscale

**Policy `sshTests` name a user as `src`**
Check: a `sshTests` entry with a group as `src`. Why: the policy check API refuses it, and the pusher shows only a JSON parse error.

## Tests and scans

**Tests assert behaviour, not source text**
Check: tests that grep `.tf` source, count lines, match exact spacing or match literal `?ref=` pins. Why: harmless `tofu fmt` realignment or a pin bump breaks them, and they prove nothing about planned values.

**The Checkov baseline can hide a new finding**
Check: a new resource that copies another root's resource address, and any inline `#checkov:skip`. Why: the baseline matches on address and check ID, not file. A new finding then passes the scan without a baseline entry.

**Test runs must not reach live or paid services**
Check: a test, seed or script that loads `.env` wholesale or keeps live provider credentials. Why: provider tests with live credentials place real orders, send texts or bill API calls.

## Application code

**Postgres names stay within 63 bytes**
Check: tables, columns, indexes, constraints, enums and generated foreign key names longer than 63 bytes. Why: Postgres truncates the name with only a NOTICE, so the database and the schema snapshot disagree.

**Do not use a new enum value in its own release**
Check: a value that `ALTER TYPE … ADD VALUE` adds, used in the same migrations, in a data write or in an index predicate. Why: the previous release and the migration transaction cannot use the value safely.

**Expand first, contract one release later**
Check: a migration that drops, narrows, adds `NOT NULL` or a CHECK, or drops a default, in the same release as the code change. Why: the deploy migrates first, so the previous release runs against the new schema during bake and rollback.

**Indexes on populated tables need `CONCURRENTLY`**
Check: a plain `CREATE INDEX` on a table that holds rows. Why: the write lock blocks the table. `CONCURRENTLY` cannot run in the migration transaction, so raise it first.

**Gates list the values they admit**
Check: a gate over an enum or closed set that lists refused values. Why: a new value then passes the gate silently.

**Do not raise the isolation level**
Check: code that sets an isolation level above READ COMMITTED. Why: the code assumes READ COMMITTED everywhere. Use an advisory lock or a unique index.

**New routes need a role-scope test row**
Check: a new firm route without a row in the viewer, contributor and partner scope tests. Check that a workspace guard is not used as an authentication guard. Why: the wrong scope helper exposes or refuses orders to restricted roles.

**External form values come from the provider's options**
Check: a payload to an order provider with a value the provider's form does not offer. Why: the provider accepts any payload and then stalls or cancels the order.

**The worker must receive SIGTERM once**
Check: a worker start through `pnpm run` or bare `tsx`. Why: `pnpm run` does not deliver SIGTERM, and bare `tsx` relays it twice. The worker then dies mid-job.

**Instrumentation loads before the instrumented libraries**
Check: an ESM entry point that starts Sentry after it imports `pg` or similar. Why: the libraries load first, so traces carry no database spans.

**Avoid per-item recomputation in one request**
Check: a loop that runs a full recompute or many small queries for each item a request saves. Why: each query is fast, but the request becomes slow and fires latency alarms.

**Seed and test runs must not change shared identities**
Check: a seed or preview run that sets identity provisioning variables against a shared identity tenant. Why: it resets the shared test user that other environments' tests use.

**Comments that state order, count, timing or gating are often wrong**
Check: each comment that says "newest first", "runs every T" or "only when Y" against the code beside it. Why: these claims are the most frequent defect in this codebase.
