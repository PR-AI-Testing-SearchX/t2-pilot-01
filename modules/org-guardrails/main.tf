resource "aws_organizations_policy" "deny_region" {
  name        = "prt-deny-outside-apse2"
  description = "Deny API calls outside ap-southeast-2, except for the platform admin role"
  type        = "SERVICE_CONTROL_POLICY"
  content     = data.aws_iam_policy_document.deny_region.json
}

data "aws_iam_policy_document" "deny_region" {
  statement {
    sid       = "DenyOutsideSydney"
    effect    = "Deny"
    not_actions = ["iam:*", "organizations:*", "sts:*", "support:*"]
    resources = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = ["ap-southeast-2"]
    }
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:sts::*:assumed-role/AWSReservedSSO_${var.admin_permission_set}_*/*"]
    }
  }
}
