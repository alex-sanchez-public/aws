# Production-grade infrastructure for AWS EKS

## Goals

This repository shows AI agents building a working, production-style AWS environment with Terraform, with human review. Every change and review is ranked against these goals, in priority order:

1. **Security**: least privilege, no static credentials, encryption everywhere, and no public exposure by default.
2. **Cost efficiency**: no idle spend that doesn't buy security or required availability.
3. **Human manageability**: one source of truth per setting, no duplicated code, docs that match the code, and a deploy you can reproduce.

When two goals conflict, the higher one wins.

## EKS Fargate + RDS + Secrets Manager Terraform Configuration

### Zero static AWS credentials: GitHub Actions OIDC + IRSA for all pod access

## Repository Structure

```
terraform/
├── bootstrap/          # One-time state backend (S3 + DynamoDB + KMS)
├── envs/
│   └── primary/        # us-west-2 environment (main.tf, variables.tf, outputs.tf)
└── modules/
    ├── eks/            # EKS cluster, Fargate profiles, IRSA boundary, add-ons
    ├── networking/     # VPC, subnets, NAT, NACLs, flow logs
    ├── rds/            # PostgreSQL 16, KMS, subnet group, security group
    ├── s3/             # App buckets, KMS, lifecycle, public-access-block
    └── secrets/        # Secrets Manager, KMS, IRSA roles (app + ESO)
```

`.gitignore` excludes: `*.tfstate*`, `.terraform/`, `*.tfvars`, `*.pem`, `*.key`, `.env*`

---

## Key Architecture

| Component | Decision | Why |
|-----------|----------|-----|
| **EKS workloads** | Fargate-only (no EC2 node groups) | Serverless, reduced overhead, smaller attack surface |
| **RDS** | db.t4g.micro, PostgreSQL 16, multi-AZ, `manage_master_user_password=true` | Smallest HA option; password never touches Terraform state |
| **Credentials** | AWS Secrets Manager + IRSA via OIDC | Zero static keys in cluster or CI/CD; pod-level access via service accounts |
| **KMS encryption** | Separate keys for EKS secrets, RDS, S3, Secrets Manager | Defense in depth; independent key rotation/revocation |
| **Networking** | 3 AZs, public/private/db subnets, 1 NAT per AZ, NACLs on db subnet | HA, resilient NAT, restricted DB access from private CIDRs only |
| **State backend** | S3 + DynamoDB lock (per region, TLS-only, encrypted) | Safe, durable remote state; prevents concurrent modifications |
| **CI/CD** | GitHub Actions + OIDC (no AWS credentials in GitHub Secrets) | Passwordless authentication; roles scoped to plan/apply only |
| **DR** | Passive standby in us-east-1 (read replica RDS, minimal EKS) | Multi-region resilience; promote read replica on failover |

---

## IAM Role Design

| Role | Assumed by | Permissions |
|------|-----------|-------------|
| `eks-cluster-admin` | Terraform + human operators | EKS cluster admin access |
| `<env>-app` | `production/app` service account (IRSA) | Secrets Manager read + RDS IAM auth |
| `<env>-external-secrets-operator` | ESO pod (IRSA) | Secrets Manager read (sync only) |
| `<env>-app-secrets-reader` | Available for K8s-native consumers | Secrets Manager read |
| `github-actions` | GitHub Actions workflows (OIDC) | EKS describe + ECR push/pull |

---

## Bootstrap (One-Time Per Region)

Before deploying any environment, initialize Terraform state backend:

```bash
cd terraform/bootstrap
terraform init
terraform apply \
  -var="environment=primary" \
  -var="aws_region=us-west-2"
```

Save all three outputs — you will need them in the next step:

```bash
terraform output bucket_name   # tf-state-primary-us-west-2-<ACCOUNT_ID>
terraform output kms_key_arn   # arn:aws:kms:us-west-2:<ACCOUNT_ID>:key/<KEY_ID>
terraform output table_name    # tf-lock-primary-us-west-2
```

> If you lose the KMS key ARN, retrieve it with:
> ```bash
> aws kms list-aliases --region us-west-2 | grep tf-state-primary
> aws kms describe-key --key-id alias/tf-state-primary-us-west-2 --query 'KeyMetadata.Arn'
> ```

Hard-code all three outputs into `envs/primary/main.tf` backend block:

```hcl
terraform {
  backend "s3" {
    bucket         = "tf-state-primary-us-west-2-<ACCOUNT_ID>"  # from bootstrap
    key            = "primary/terraform.tfstate"
    region         = "us-west-2"
    encrypt        = true
    kms_key_id     = "arn:aws:kms:us-west-2:<ACCOUNT_ID>:key/<KEY_ID>"  # from bootstrap
    dynamodb_table = "tf-lock-primary-us-west-2"  # from bootstrap
  }
}
```

> **Why `kms_key_id` is required:** the state bucket policy enforces SSE-KMS on every
> `PutObject`. Terraform's default `encrypt = true` uses SSE-S3 (AES256), which
> triggers an explicit deny. Specifying `kms_key_id` switches Terraform to SSE-KMS
> and satisfies the bucket policy.

**IAM permissions required** for the deploying user/role, scoped to the state backend resources:

> **Why this is a manual admin step — not Terraform:**
> This is a chicken-and-egg problem. Terraform needs credentials to run, and the deploying
> user needs this policy to access the remote state backend. Since Terraform can't grant its
> own operator permissions before it has permission to run, an admin must attach this policy
> first. This is intentional separation of concerns: an admin controls who can operate
> infrastructure; operators run Terraform within those bounds.

An admin should run this once per deploying user, using the outputs from the bootstrap apply:

```json
{
  "Effect": "Allow",
  "Action": [
    "s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket",
    "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem",
    "kms:GenerateDataKey", "kms:Decrypt"
  ],
  "Resource": [
    "arn:aws:s3:::tf-state-primary-us-west-2-<ACCOUNT_ID>",
    "arn:aws:s3:::tf-state-primary-us-west-2-<ACCOUNT_ID>/*",
    "arn:aws:dynamodb:us-west-2:<ACCOUNT_ID>:table/tf-lock-primary-us-west-2",
    "arn:aws:kms:us-west-2:<ACCOUNT_ID>:key/<KEY_ID>"
  ]
}
```

```bash
# Admin runs this — not the deploying user
aws iam put-user-policy \
  --user-name <deploying-user-name> \
  --policy-name terraform-state-access \
  --policy-document file://iam-tf-state-policy.json
```

> If the deploying principal is an IAM **role** (e.g. CI/CD or SSO-federated), use
> `aws iam put-role-policy --role-name <role-name>` instead.

---

## First Run (After Bootstrap)

1. **Create your `terraform.tfvars`** from the provided template (gitignored — never committed):

   ```bash
   cp terraform/envs/primary/terraform.tfvars.template terraform/envs/primary/terraform.tfvars
   # Edit terraform.tfvars and fill in the placeholder values
   ```

   Required variables (no defaults):

   | Variable | Example |
   |---|---|
   | `cluster_name` | `"my-eks-cluster"` |
   | `db_name` | `"appdb"` |
   | `db_username` | `"appuser"` |
   | `github_repo` | `"my-org/my-repo"` |

   > The `eks-cluster-admin` IAM role is created automatically by Terraform —
   > no manual setup required.

2. **Create your `backend.hcl`** from the provided template (gitignored — never committed):

   ```bash
   cp terraform/envs/primary/backend.hcl.template terraform/envs/primary/backend.hcl
   # Fill in ACCOUNT_ID and KEY_ID using outputs from terraform/bootstrap
   ```

   Get the values:
   ```bash
   cd terraform/bootstrap
   terraform output bucket_name   # → bucket
   terraform output kms_key_arn   # → kms_key_id
   ```

3. **Deploy the primary environment:**

   ```bash
   cd terraform/envs/primary
   terraform init -backend-config=backend.hcl
   terraform plan  -var-file="terraform.tfvars"
   terraform apply -var-file="terraform.tfvars"
   ```

---

## Networking

- **VPC CIDR**: 10.0.0.0/16 (primary) / 10.1.0.0/16 (DR)
- **Subnets** (3 AZs, /20 each):
  - Public (3): internet-facing, NAT gateways, ALB
  - Private (3): EKS Fargate pods, app workloads
  - DB (3): RDS only, no default route, NACLs allow 5432 from private CIDRs

---

## EKS

**Cluster features:**

- Kubernetes 1.37
- Fargate profiles: `kube-system`, `default`, `production`, `staging`, `external-secrets`
- KMS envelope encryption for Kubernetes secrets
- OIDC provider for IRSA
- IRSA permission boundary on all pod roles (prevents privilege escalation)

**ALB Ingress Controller** (Helm-deployed):

- IRSA role: `sts:AssumeRoleWithWebIdentity` from OIDC provider
- Manages AWS ALBs from Kubernetes Ingress resources

---

## RDS

- **Engine**: PostgreSQL 16
- **Instance**: db.t4g.micro (burstable, Graviton2)
- **Password**: managed by AWS Secrets Manager (`manage_master_user_password=true`) — never stored in Terraform state
- **Encryption**: KMS CMK (dedicated per environment)
- **Access from pods**: RDS IAM authentication via `rds-db:connect` (no password needed)

---

## Secrets Manager

**App secrets** (not RDS password, which is auto-managed):

- Module creates one secret per `var.secret_names` entry
- Path format: `<environment>/<name>` (e.g. `primary/jwt-secret`)
- Encrypted with dedicated KMS CMK

**Two access patterns:**

| Pattern | How | Use when |
|---|---|---|
| **Direct IRSA** | Pod → Secrets Manager via `production/app` service account | Web app, long-running services |
| **ESO (K8s-native)** | ESO syncs secret → K8s Secret → pod mounts it | Jobs, init containers, Helm charts |

**External Secrets Operator** (Helm-deployed): syncs secrets to Kubernetes Secrets automatically.

---

## S3

- **Buckets**: map of `bucket_name → config` (versioning, lifecycle days, etc.)
- KMS encrypted, public access blocked, TLS-only bucket policy
- IRSA role for pod access scoped per bucket

---

## GitHub Actions OIDC CI/CD

### How it works

GitHub Actions mints a short-lived OIDC token per workflow run. The token is exchanged for temporary AWS credentials via `AssumeRoleWithWebIdentity` — no static keys stored anywhere.

The IAM OIDC provider and `github-actions` role are **created by Terraform** (no manual setup needed). The role trust policy is scoped to this repository only.

### Workflows

**`tf-plan.yml`** (PR trigger):
- Authenticates via OIDC → `github-actions` role
- Runs `terraform init`, `fmt -check`, `validate`, `plan`
- Posts plan output as PR comment (truncated if >60KB)
- Fails if plan fails

**`tf-apply.yml`** (push to `main`):
- Authenticates via OIDC → `github-actions` role
- Runs `terraform init`, `validate`, `apply -auto-approve`
- Environment guard: `production` (manual approval gated in GitHub)

**`secret-scan.yml`** (all PR/push events):
- TruffleHog: fail if any verified secret detected
- Prevents accidental credential commits

### GitHub Secrets required

Add two repository secrets under **Settings → Secrets and variables → Actions**:

| Secret | Value | How to get it |
|--------|-------|---------------|
| `TF_PLAN_ROLE_ARN` | `arn:aws:iam::<ACCOUNT_ID>:role/github-actions` | `terraform output github_actions_role_arn` |
| `TF_APPLY_ROLE_ARN` | `arn:aws:iam::<ACCOUNT_ID>:role/github-actions` | `terraform output github_actions_role_arn` |

> Run `terraform output github_actions_role_arn` after the first apply to get the exact ARN.
> Never commit the ARN directly — always use secrets.

**No `AWS_ACCESS_KEY_ID` or `AWS_SECRET_ACCESS_KEY` ever stored.**

---

## DR Environment (us-east-1)

```bash
cd terraform/envs/dr
terraform init
terraform apply -var-file="terraform.tfvars"
```

**DR differs from primary:**

- Region: us-east-1 (3 AZs)
- RDS: read replica of primary (promotes to standalone on failover)
- EKS: minimal Fargate cluster (scale up on failover)
- Same VPC CIDR range: 10.1.0.0/16

**Failover procedure** (manual):

1. Promote RDS read replica to standalone primary
2. Update DNS to point to DR ALB
3. Scale up EKS Fargate profiles in DR region
4. Verify pod connectivity to promoted RDS instance

---

## Deployment Checklist

- [ ] Bootstrap state backend (`terraform/bootstrap`)
- [ ] Hardcode backend values in `envs/primary/main.tf` backend block
- [ ] Run `terraform apply` in `envs/primary`
- [ ] Configure kubectl: `aws eks update-kubeconfig --role-arn arn:aws:iam::<ACCOUNT_ID>:role/eks-cluster-admin`
- [ ] Verify all pods running: `kubectl get pods -A`
- [ ] Add `TF_PLAN_ROLE_ARN` and `TF_APPLY_ROLE_ARN` GitHub repository secrets (value from `terraform output github_actions_role_arn`)
- [ ] Create a PR touching `terraform/` → verify `tf-plan.yml` authenticates via OIDC and posts plan comment
- [ ] Merge to main → verify `tf-apply.yml` runs cleanly
- [ ] Test RDS IAM auth from pod (see Verification section)
- [ ] Test ESO secret sync (see Verification section)

---

## Security Best Practices

✓ **In this config:**

- KMS CMKs with annual rotation for all sensitive data (EKS secrets, RDS, S3, app secrets)
- RDS password managed by AWS (never in Terraform state)
- IRSA: pod credentials via OIDC (no static keys in cluster)
- Fargate: serverless compute (no unmanaged node footprint)
- NACLs: DB subnet isolated (5432 only from private CIDRs)
- VPC Flow Logs: all traffic logged to CloudWatch
- S3 bucket policies: deny non-HTTPS, public access blocked
- GitHub Actions: zero AWS keys stored; OIDC + temporary STS tokens only
- TruffleHog: pre-commit secret scanning (CI/CD gate)
- IRSA permission boundary: prevents pod roles from escalating privileges
- Separate IRSA roles per component (ESO, app) — independent blast radius

✗ **Still required (operational):**

- `.gitignore` and pre-commit hooks (enforced locally + CI)
- Secrets Manager secret values populated for your app
- RDS database backups tested regularly
- Multi-region failover procedure documented and rehearsed
- IAM role permissions audited quarterly

---

## Verification

After `terraform apply`:

1. **EKS cluster reachable**

   ```bash
   aws eks update-kubeconfig \
     --region us-west-2 \
     --name <cluster_name> \
     --role-arn arn:aws:iam::<ACCOUNT_ID>:role/eks-cluster-admin
   kubectl cluster-info
   kubectl get pods -A
   ```

2. **ALB Controller running**

   ```bash
   kubectl get pods -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller
   ```

3. **External Secrets Operator running**

   ```bash
   kubectl get pods -n external-secrets
   kubectl get secretstore -n external-secrets
   kubectl get externalsecret -n external-secrets
   ```

4. **RDS IAM auth from pod**

   ```bash
   kubectl run rds-test --image=amazon/aws-cli -n production --rm -it --restart=Never \
     --overrides='{"spec":{"serviceAccountName":"app"}}' \
     -- rds describe-db-instances --region us-west-2 \
     --query 'DBInstances[0].DBInstanceIdentifier' --output text
   ```

5. **Secrets Manager via IRSA**

   ```bash
   kubectl run secrets-test --image=amazon/aws-cli -n production --rm -it --restart=Never \
     --overrides='{"spec":{"serviceAccountName":"app"}}' \
     -- secretsmanager get-secret-value \
     --secret-id <environment>/<secret-name> \
     --query 'SecretString' --output text
   ```

6. **GitHub Actions OIDC**

   Create a PR touching any file under `terraform/` → verify:
   - `tf-plan.yml` runs and posts a plan comment
   - No `AWS_ACCESS_KEY_ID` appears in workflow logs
   - `secret-scan.yml` passes

---

## Troubleshooting

| Issue | Diagnosis | Fix |
|-------|-----------|-----|
| `terraform init` fails: "backend bucket does not exist" | Bootstrap not run | Run `terraform/bootstrap` first |
| `terraform plan` hangs or times out | EKS/RDS creation takes time | Rerun after 10–15 minutes |
| Pod stuck in `Pending` | Namespace not in any Fargate profile | Add namespace selector to `aws_eks_fargate_profile.app` in `modules/eks/main.tf` |
| ALB controller pod stuck in `Pending` | No Fargate capacity or no IP space | Verify Fargate profile selector, check VPC subnet CIDR |
| Pod cannot read Secrets Manager | IRSA trust policy condition mismatch | Verify OIDC URL (no `https://`), SA selector namespacing, `aud=sts.amazonaws.com` |
| RDS password not in Secrets Manager | `manage_master_user_password` not set | Reapply RDS module with flag; check RDS instance secret ARN in module outputs |
| External Secrets webhook cert invalid | Webhook cert generated with pod DNS, not service DNS | Delete webhook: `kubectl delete validatingwebhookconfigurations externalsecret-validate secretstore-validate` then reapply. **Production fix**: see Optional: Production Hardening below |
| `AccessDenied` on RDS from pod | Permission boundary missing RDS actions | Verify `rds:DescribeDBInstances` and `rds-db:connect` are in `modules/eks/main.tf` IRSA boundary policy |
| `no identity-based policy allows` | IAM policy resource ARN uses wrong separator | RDS ARNs use `:` not `/` — ensure resource is `arn:aws:rds:<region>:<account>:db:*` |

---

## Optional: Production Hardening

### External Secrets Operator — Webhook Certificate Management

The External Secrets helm chart generates self-signed webhook certificates at deploy time. These certificates are tied to the pod IP, not the service DNS name, causing validation errors when the pod restarts or is rescheduled.

**For production deployments**, install cert-manager and enable it in the External Secrets helm values:

```hcl
# In terraform/envs/primary/main.tf, add to helm_release.external_secrets:
set {
  name  = "certManager.enabled"
  value = "true"
}
```

This tells the helm chart to use cert-manager's Certificate resource to generate and rotate the webhook cert properly, removing the need to manually delete and recreate the webhook.

Cert-manager installation:
```bash
helm repo add jetstack https://charts.jetstack.io
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace \
  --set installCRDs=true
```

---

## Cost Optimization

- Fargate pricing is per-pod-hour (no idle node costs)
- db.t4g.micro: ~$9/month (burstable, Graviton2)
- RDS multi-AZ adds ~100% (standby replica)
- S3 lifecycle rules: auto-transition to cheaper tiers
- KMS: $1/month per key + API calls (~0.03 per 10k)
- DynamoDB on-demand (PAY_PER_REQUEST): ~$0.25/M writes + $0.25/M reads
- NAT Gateway: ~$32/month per AZ (3 AZs = ~$96)
- VPC Flow Logs: ~$0.50/M records stored

**Rough total**: $500–$800/month (small app + 3 AZs HA).

---

## References

- [EKS Fargate Architecture](https://docs.aws.amazon.com/eks/latest/userguide/fargate.html)
- [IRSA Setup](https://docs.aws.amazon.com/eks/latest/userguide/iam-roles-for-service-accounts.html)
- [AWS Load Balancer Controller](https://kubernetes-sigs.github.io/aws-load-balancer-controller/)
- [External Secrets Operator](https://external-secrets.io/)
- [GitHub Actions OIDC](https://docs.github.com/en/actions/deployment/security-hardening-your-deployments/about-security-hardening-with-openid-connect)
- [RDS IAM Authentication](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.IAMDBAuth.html)
- [RDS Secrets Manager Integration](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)
